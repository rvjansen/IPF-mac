import SwiftUI
import ImageIO

#if os(iOS)
private typealias MarkdownColor = UIColor
#else
private typealias MarkdownColor = NSColor
#endif

// cREXX splits a document into sections and blocks. Parse inline markup
// once, off the main thread, so search and drawing use the same text.
struct MarkdownDocument {
    struct Section {
        let topic: Book.Topic
        let blocks: [Block]
        let text: String
    }

    enum Block {
        case paragraph(AttributedString)
        case quote(AttributedString)
        case item(Int, String, AttributedString)
        case code(String, String)
        case table(Table)
        case image(String, URL)
        case rule
    }

    struct Table {
        let rows: [[AttributedString]]
        let alignment: [HorizontalAlignment]

        init?(_ source: String, inline: (String) -> AttributedString) {
            let lines = source.split(separator: "\n")
            guard lines.count >= 2 else { return nil }
            let header = Self.cells(lines[0])
            let marks = Self.cells(lines[1])
            guard header.count == marks.count, (1...64).contains(header.count) else { return nil }
            alignment = marks.map {
                $0.hasSuffix(":") ? ($0.hasPrefix(":") ? .center : .trailing) : .leading
            }
            rows = [header.map(inline)] + lines.dropFirst(2).map { line in
                let cells = Self.cells(line)
                return header.indices.map { inline($0 < cells.count ? cells[$0] : "") }
            }
        }

        static func cells(_ line: Substring) -> [String] {
            var cells = [String]()
            var cell = ""
            var escaped = false
            for ch in line.dropFirst(line.first == "|" ? 1 : 0) {
                if ch == "|" && !escaped {
                    cells.append(cell.trimmingCharacters(in: .whitespaces))
                    cell = ""
                } else {
                    if ch == "|" && escaped { cell.removeLast() }
                    cell.append(ch)
                }
                escaped = ch == "\\" && !escaped
            }
            if !cell.isEmpty { cells.append(cell.trimmingCharacters(in: .whitespaces)) }
            return cells
        }
    }

    let url: URL
    let sections: [Section]
    let anchors: [String: Int]

    init(book: Book, url: URL) throws {
        self.url = url
        var sections = [Section]()
        var anchors = [String: Int]()
        var suffixes = [String: Int]()
        let groups = try book.topics.map { try book.blocks($0) }
        let parser = InlineParser(groups)
        let inline = parser.parse
        for topic in book.topics {
            try Task.checkCancellation()
            let title = String(inline(topic.title).characters)
            let base = Self.slug(title)
            var key = base
            while anchors[key] != nil {
                suffixes[base, default: 0] += 1
                key = base + "-" + String(suffixes[base, default: 0])
            }
            anchors[key] = topic.index
            let heading = Book.Topic(index: topic.index, title: title, hidden: false, level: topic.level)
            var blocks = [Block]()
            var text = [String]()
            for part in groups[topic.index] {
                try Task.checkCancellation()
                let style = (part.markdownStyle ?? "").split(separator: " ")
                switch style.first {
                case "reference": continue
                case "rule":
                    blocks.append(.rule)
                case "code":
                    blocks.append(.code(String(style.dropFirst().first ?? ""), part.text))
                    text.append(part.text)
                case "table":
                    if let table = Table(part.text, inline: inline) {
                        blocks.append(.table(table))
                        for row in table.rows { text.append(row.map { String($0.characters) }.joined(separator: " ")) }
                    } else {
                        blocks.append(.paragraph(inline(part.text)))
                        text.append(part.text)
                    }
                default:
                    let value = inline(part.text)
                    text.append(String(value.characters))
                    if style.first == "quote" {
                        blocks.append(.quote(value))
                    } else if style.first == "item", style.count == 3 {
                        blocks.append(.item(Int(style[1]) ?? 0, String(style[2]), value))
                    } else {
                        var start = value.startIndex
                        for run in value.runs {
                            guard let image = run.imageURL else { continue }
                            if start < run.range.lowerBound {
                                blocks.append(.paragraph(AttributedString(value[start..<run.range.lowerBound])))
                            }
                            blocks.append(.image(String(value[run.range].characters), image))
                            start = run.range.upperBound
                        }
                        if start < value.endIndex {
                            blocks.append(.paragraph(AttributedString(value[start...])))
                        }
                    }
                }
            }
            sections.append(Section(topic: heading, blocks: blocks, text: text.joined(separator: "\n")))
        }
        self.sections = sections
        self.anchors = anchors
    }

    static func slug(_ title: String) -> String {
        String(title.lowercased().filter { $0.isLetter || $0.isNumber || "-_ ".contains($0) })
            .replacingOccurrences(of: " ", with: "-")
    }

    func target(_ fragment: String) -> Int? {
        let name = fragment.removingPercentEncoding ?? fragment
        return anchors[name] ?? anchors[Self.slug(name)]
    }

    // Embedded images stay under the document directory. An explicit
    // click can also follow a relative link to a sibling document.
    func localFile(_ link: URL, userInitiated: Bool = false) -> URL? {
        guard link.scheme == nil, link.host == nil, !link.path.isEmpty, !link.path.hasPrefix("/") else { return nil }
        let root = url.deletingLastPathComponent().resolvingSymlinksInPath()
        let file = root.appendingPathComponent(link.path).standardizedFileURL.resolvingSymlinksInPath()
        guard userInitiated || file.pathComponents.starts(with: root.pathComponents),
              (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { return nil }
        return file
    }

    func search(_ query: String) async throws -> [Book.Hit] {
        var hits = [Book.Hit]()
        for section in sections {
            try Task.checkCancellation()
            let text = section.topic.title + "\n" + section.text
            if let range = text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) {
                let excerpt = text[..<range.lowerBound].suffix(35) + text[range.lowerBound...].prefix(90)
                hits.append(Book.Hit(index: section.topic.index,
                                     excerpt: String(excerpt).replacingOccurrences(of: "\n", with: " ")))
            }
        }
        return hits
    }
}

// Supply only the definitions used by this block to Foundation. A link
// may refer to a definition after the current section or in another one.
private struct InlineParser {
    private var definitions = [String: String]()

    init(_ groups: [[Book.Block]]) {
        for block in groups.joined() where block.markdownStyle == "reference" {
            if let end = block.text.range(of: "]:") {
                let key = block.text[..<end.lowerBound].dropFirst().lowercased()
                if definitions[key] == nil { definitions[key] = block.text }
            }
        }
    }

    func parse(_ text: String) -> AttributedString {
        var source = text
        var syntax = AttributedString.MarkdownParsingOptions.InterpretedSyntax.inlineOnlyPreservingWhitespace
        if !definitions.isEmpty && text.contains("[") {
            var added = Set<String>()
            for fragment in text.split(separator: "[", omittingEmptySubsequences: false).dropFirst() {
                guard let end = fragment.firstIndex(of: "]") else { continue }
                let key = fragment[..<end].lowercased()
                if let definition = definitions[key], added.insert(key).inserted {
                    source += "\n\n" + definition
                    syntax = .full
                }
            }
        }
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: syntax,
                                                              failurePolicy: .returnPartiallyParsedIfPossible)
        return (try? AttributedString(markdown: source, options: options)) ?? AttributedString(text)
    }
}

private struct VisibleSection: PreferenceKey {
    static var defaultValue: Int? { nil }
    static func reduce(value: inout Int?, nextValue: () -> Int?) {
        if let next = nextValue() { value = next }
    }
}

struct MarkdownPage: View {
    let document: MarkdownDocument
    let index: Int
    let continuous: Bool
    let size: CGFloat
    let mono: Bool
    let query: String
    let didScroll: (Int) -> Void
    @State private var visible: Int?

    var body: some View {
        GeometryReader { viewport in
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(continuous ? document.sections.indices : index..<(index + 1), id: \.self) { i in
                            section(document.sections[i])
                                .frame(maxWidth: 840, alignment: .leading)
                                .padding(.horizontal, 34)
                                .padding(.top, 28)
                                .frame(maxWidth: .infinity,
                                       minHeight: continuous && i == document.sections.count - 1 ? viewport.size.height : 0,
                                       alignment: .top)
                                .background {
                                    if continuous {
                                        GeometryReader { area in
                                            let frame = area.frame(in: .named("reading"))
                                            Color.clear.preference(key: VisibleSection.self,
                                                value: frame.minY <= 30 && frame.maxY > 30 ? i : nil)
                                        }
                                    }
                                }.id(i)
                        }
                    }
                    .padding(.bottom, 50)
                    .textSelection(.enabled)
                    .font(.system(size: size, design: mono ? .monospaced : .default))
                }
                .coordinateSpace(name: "reading")
#if os(iOS)
                .background(Color(uiColor: .systemBackground))
#else
                .background(Color(nsColor: .textBackgroundColor))
#endif
                .onPreferenceChange(VisibleSection.self) { visible = $0 }
                .task(id: visible) {
                    // Ignore intermediate sections while a jump is settling.
                    guard continuous, let visible, visible != index, query.isEmpty else { return }
                    try? await Task.sleep(nanoseconds: 160_000_000)
                    if !Task.isCancelled { didScroll(visible) }
                }
                .task(id: index) {
                    guard continuous, index != visible else { return }
                    proxy.scrollTo(index, anchor: .top)
                    // Lazy stacks estimate unseen heights on the first pass.
                    try? await Task.sleep(nanoseconds: 65_000_000)
                    if !Task.isCancelled { proxy.scrollTo(index, anchor: .top) }
                }
            }
        }
    }

    private func section(_ section: MarkdownDocument.Section) -> some View {
        let level = continuous ? section.topic.level : 1
        return VStack(alignment: .leading, spacing: 0) {
            Text(highlight(AttributedString(section.topic.title)))
                .font(.system(size: size * (level == 1 ? 2 : level == 2 ? 1.55 : 1.22), weight: .bold))
                .accessibilityAddTraits(.isHeader)
                .padding(.bottom, 10)
            if level <= 2 { Divider() }
            ForEach(section.blocks.indices, id: \.self) { i in
                block(section.blocks[i])
            }
        }
    }

    private func highlight(_ source: AttributedString) -> AttributedString {
        guard !query.isEmpty else { return source }
        var result = source
        var start = result.startIndex
        while start < result.endIndex,
              let match = result[start...].range(of: query, options: [.caseInsensitive, .diacriticInsensitive]),
              match.upperBound > start {
            result[match].backgroundColor = Color.yellow.opacity(0.38)
            start = match.upperBound
        }
        return result
    }

    private func prose(_ source: AttributedString) -> some View {
        var value = highlight(source)
        for run in source.runs where run.inlinePresentationIntent?.contains(.code) == true {
            value[run.range].font = .system(size: size * 0.92, design: .monospaced)
            if run.backgroundColor == nil && query.isEmpty {
                value[run.range].backgroundColor = Color.secondary.opacity(0.12)
            }
        }
        return Text(value).lineSpacing(size * 0.28).fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private func block(_ block: MarkdownDocument.Block) -> some View {
        switch block {
        case .paragraph(let value):
            prose(value).padding(.top, 14)
        case .quote(let value):
            HStack(spacing: 12) {
                Capsule().fill(Color.accentColor.opacity(0.55)).frame(width: 4)
                prose(value).foregroundStyle(.secondary).padding(.vertical, 4)
            }.fixedSize(horizontal: false, vertical: true).padding(.top, 14)
        case .item(let indent, let marker, let value):
            HStack(alignment: .firstTextBaseline, spacing: 9) {
                Group {
                    if marker == "done" || marker == "todo" {
                        Image(systemName: marker == "done" ? "checkmark.square.fill" : "square")
                            .foregroundStyle(marker == "done" ? Color.accentColor : .secondary)
                            .accessibilityLabel(marker == "done" ? "Completed" : "Incomplete")
                    } else {
                        Text(marker.count == 1 ? "•" : marker).monospacedDigit().foregroundStyle(.secondary)
                    }
                }.frame(minWidth: size, alignment: .trailing)
                prose(value)
            }.padding(.leading, CGFloat(min(indent, 16)) * size * 0.7).padding(.top, 8)
        case .rule:
            Divider().padding(.vertical, 16)
        case .code(let language, let source):
            MarkdownCode(language: language, source: source, size: size, query: query)
                .padding(.top, 14)
        case .table(let table):
            ScrollView(.horizontal) {
                Grid(alignment: .topLeading, horizontalSpacing: 0, verticalSpacing: 0) {
                    ForEach(table.rows.indices, id: \.self) { row in
                        GridRow {
                            ForEach(table.alignment.indices, id: \.self) { col in
                                prose(table.rows[row][col])
                                    .fontWeight(row == 0 ? .semibold : .regular)
                                    .frame(maxWidth: 360, alignment: Alignment(horizontal: table.alignment[col], vertical: .top))
                                    .padding(.horizontal, 12).padding(.vertical, 9)
                                    .gridColumnAlignment(table.alignment[col])
                            }
                        }
                        .background(Color.secondary.opacity(row == 0 ? 0.14 : row.isMultiple(of: 2) ? 0.06 : 0))
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(.quaternary))
                .padding(1)
            }.padding(.top, 14)
        case .image(let alt, let link):
            MarkdownImage(document: document, link: link, alt: alt).padding(.top, 14)
        }
    }
}

private struct MarkdownImage: View {
    let document: MarkdownDocument
    let link: URL
    let alt: String
    @State private var bitmap: CGImage?
    @State private var finished = false

    var body: some View {
        Group {
            if let bitmap {
                ZoomableArtwork(bitmap: bitmap, description: alt)
            } else if finished {
                Label(alt.isEmpty || alt == "\u{fffc}" ? "Image unavailable" : alt, systemImage: "photo")
                    .foregroundStyle(.secondary).help(link.absoluteString)
            } else {
                ProgressView().controlSize(.small)
            }
        }.task(id: link) {
            let result = await Task.detached(priority: .utility) { [document, link] () -> CGImage? in
                guard let file = document.localFile(link),
                      ["jpg", "jpeg", "png", "gif", "webp", "bmp", "tiff", "heic"].contains(file.pathExtension.lowercased()),
                      let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }
                let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                                kCGImageSourceCreateThumbnailWithTransform: true,
                                                kCGImageSourceThumbnailMaxPixelSize: 4096]
                return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
            }.value
            guard !Task.isCancelled else { return }
            bitmap = result
            finished = true
        }
    }
}

private struct MarkdownCode: View {
    let language: String
    let source: String
    let size: CGFloat
    let query: String
    @State private var copied = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(language.isEmpty ? "Code" : language).foregroundStyle(.secondary)
                Spacer()
                Button {
#if os(iOS)
                    UIPasteboard.general.string = source
#else
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(source, forType: .string)
#endif
                    copied = true
                } label: {
                    Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                }.buttonStyle(.borderless)
                .task(id: copied) {
                    if copied {
                        try? await Task.sleep(nanoseconds: 1_500_000_000)
                        copied = false
                    }
                }
            }
            .font(.caption.weight(.medium))
            .padding(.horizontal, 14).padding(.vertical, 9)
            Divider()
            ScrollView(.horizontal) {
                Text(styled)
                    .font(.system(size: size * 0.9, design: .monospaced))
                    .lineSpacing(4).fixedSize().padding(14)
            }
        }.background(Color.secondary.opacity(0.07), in: RoundedRectangle(cornerRadius: 8))
    }

    // Lightweight highlighting for common programming and shell examples.
    private static let tokens = try! NSRegularExpression(
        pattern: #""(?:\\.|[^"\\\n])*"|'[^'\n]*'|//[^\n]*|#[^\n]*|\b(?:if|else|then|do|end|while|return|func|let|var|const|int|void|for|in|import|from|class|struct|def|true|false|nil|async|await|export|make|git|swift|cmake|say|select|when|otherwise)\b|\b\d+(?:\.\d+)?\b"#,
        options: [.caseInsensitive])

    private var styled: AttributedString {
        let text = NSMutableAttributedString(string: source)
        let range = NSRange(location: 0, length: text.length)
        if !language.isEmpty && text.length < 100_000 {
            Self.tokens.enumerateMatches(in: source, range: range) { match, _, _ in
                guard let match else { return }
                let first = (source as NSString).character(at: match.range.location)
                let color: MarkdownColor
                switch first {
                case 34, 39: color = .systemRed
#if os(iOS)
                case 35, 47: color = .secondaryLabel
#else
                case 35, 47: color = .secondaryLabelColor
#endif
                case 48...57: color = .systemBlue
                default: color = .systemPurple
                }
                text.addAttribute(.foregroundColor, value: color, range: match.range)
            }
        }
        if !query.isEmpty {
            var rest = range
            while rest.length > 0 {
                let match = (source as NSString).range(of: query, options: [.caseInsensitive, .diacriticInsensitive], range: rest)
                guard match.length > 0 else { break }
                text.addAttribute(.backgroundColor, value: MarkdownColor.systemYellow.withAlphaComponent(0.38), range: match)
                rest = NSRange(location: NSMaxRange(match), length: range.length - NSMaxRange(match))
            }
        }
        return AttributedString(text)
    }
}
