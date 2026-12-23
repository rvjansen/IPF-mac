import SwiftUI

// An adjacent destination alone does not imply a physical page turn.
struct PageNavigation {
    var index: Int?
    #if os(macOS)
    var slide: CATransitionSubtype?
    #else
    var isTurn = false
    #endif

    var selection: Int? {
        get { index }
        set { self = PageNavigation(index: newValue) }
    }
}

struct Page: View {
    let book: Book
    let index: Int
    let size: CGFloat
    let mono: Bool
    let query: String

    private func styled(_ block: Book.Block) -> AttributedString {
        let text = block.text
        var value = AttributedString(text)
        for span in block.fonts {
            let start = text.utf8.index(text.startIndex, offsetBy: span.range.lowerBound)
            let end = text.utf8.index(text.startIndex, offsetBy: span.range.upperBound)
            guard let a = AttributedString.Index(start, within: value),
                  let b = AttributedString.Index(end, within: value) else { continue }
            let range = a..<b
            if span.traits & INF_UNDERLINE != 0 { value[range].underlineStyle = .single }
            guard !block.fixed else { continue }
            let design: Font.Design = mono ? .monospaced : .default
            var font = Font.system(size: size, design: design)
            if span.traits & (INF_HEADING | INF_LARGE) != 0 {
                let scale: CGFloat = span.traits & INF_LARGE != 0 ? 1.35 : 1.15
                font = .system(size: size * scale, weight: .semibold, design: design)
            }
            if span.traits & INF_MONO != 0 { font = .custom("Menlo-Regular", fixedSize: size) }
            if span.traits & INF_BOLD != 0 { font = font.bold() }
            if span.traits & INF_ITALIC != 0 { font = font.italic() }
            value[range].font = font
        }
        for link in block.links {
            let start = text.utf8.index(text.utf8.startIndex, offsetBy: link.range.lowerBound)
            let end = text.utf8.index(text.utf8.startIndex, offsetBy: link.range.upperBound)
            if let a = AttributedString.Index(start, within: value),
               let b = AttributedString.Index(end, within: value) {
                value[a..<b].link = URL(string: "inf-topic:///\(link.target)")
                value[a..<b].underlineStyle = .single
            }
        }
        if !query.isEmpty {
            var cursor = text.startIndex
            while let match = text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive],
                                         range: cursor..<text.endIndex), match.upperBound > cursor {
                if let a = AttributedString.Index(match.lowerBound, within: value),
                   let b = AttributedString.Index(match.upperBound, within: value) {
                    value[a..<b].backgroundColor = Color.yellow.opacity(0.35)
                }
                cursor = match.upperBound
            }
        }
        if block.reflow && !mono {
            // Copy styled slices so link and search ranges survive line joining.
            var paragraph = AttributedString()
            for line in text.split(separator: "\n") {
                let body = line.drop(while: { $0 == " " })
                guard !body.isEmpty, let a = AttributedString.Index(body.startIndex, within: value),
                      let b = AttributedString.Index(body.endIndex, within: value) else { continue }
                if !paragraph.characters.isEmpty { paragraph.append(AttributedString(" ")) }
                paragraph.append(AttributedString(value[a..<b]))
            }
            return paragraph
        }
        return value
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("TOPIC \(index + 1) OF \(book.topics.count)")
                    .font(.caption.bold()).tracking(1).foregroundStyle(.secondary)
                Text(book.topics[index].title).font(.largeTitle.bold())
                Divider()
                if let blocks = try? book.blocks(book.topics[index]) {
                    ForEach(blocks.indices, id: \.self) { i in
                        let block = blocks[i]
                        if let offset = block.image {
                            if block.imageFit {
                                FittedArtwork(book: book, offset: offset)
                            } else {
                                EmbeddedImage(book: book, offset: offset)
                            }
                        } else if block.fixed {
                            ScrollView(.horizontal) {
                                Text(styled(block))
                                    .font(.custom("Menlo-Regular", fixedSize: size))
                                    .kerning(0)
                                    .fixedSize(horizontal: true, vertical: true)
                                    .padding(.bottom, 8)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        } else {
                            Text(styled(block))
                                .font(.system(size: size, design: mono ? .monospaced : .default))
                                .lineSpacing(mono ? 0 : 5)
                        }
                    }
                } else {
                    Text("Unable to decode this topic.")
                }
            }
            .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            .padding(36)
        }
#if os(macOS)
        .background(Color(nsColor: .textBackgroundColor))
#endif
    }
}

struct EmbeddedImage: View {
    let book: Book
    let offset: Int

    var body: some View {
        if let bitmap = try? book.bitmap(at: offset) {
            ScrollView(.horizontal) {
                Image(decorative: bitmap, scale: 1)
                    .interpolation(.none)
                    .fixedSize()
                    .padding(.bottom, 8)
            }
        } else {
            Label("Image unavailable", systemImage: "photo")
                .foregroundStyle(.secondary)
        }
    }
}

// Large screenshots can take longer to decode than the rest of the topic.
// Keep the original pixels across window resizes and full-size toggles.
private struct FittedArtwork: View {
    let book: Book
    let offset: Int
    @State private var bitmap: CGImage?
    @State private var failed = false

    var body: some View {
        if let bitmap {
            ZoomableArtwork(bitmap: bitmap)
        } else if failed {
            Label("Image unavailable", systemImage: "photo")
        } else {
            ProgressView("Loading image…")
                .task {
                    let result = await Task.detached { [book, offset] in
                        try? book.bitmap(at: offset)
                    }.value
                    guard !Task.isCancelled else { return }
                    bitmap = result
                    failed = result == nil
                }
        }
    }
}

struct ZoomableArtwork: View {
    let bitmap: CGImage
    var description = ""
    @State private var fullSize = false

    private var action: String {
        fullSize ? "Fit image to page width" : "Show image at full size"
    }

    var body: some View {
        let image = Image(decorative: bitmap, scale: 1)
        if fullSize {
            ScrollView(.horizontal) {
                Button { fullSize = false } label: {
                    image.interpolation(.none).fixedSize()
                }
                .buttonStyle(.plain)
                .accessibilityLabel(description.isEmpty ? action : description + ", " + action)
                .help(action)
            }
        } else {
            Button { fullSize = true } label: {
                image.resizable().interpolation(.high).scaledToFit()
                    .frame(maxWidth: CGFloat(bitmap.width))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(description.isEmpty ? action : description + ", " + action)
            .help(action)
        }
    }
}
