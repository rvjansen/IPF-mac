import SwiftUI
import PDFKit
import UniformTypeIdentifiers

private extension View {
    @ViewBuilder
    func onValueChange<Value: Equatable>(of value: Value, perform action: @escaping (Value) -> Void) -> some View {
        if #available(macOS 14, *) {
            onChange(of: value) { _, newValue in action(newValue) }
        } else {
            onChange(of: value, perform: action)
        }
    }
}

@main
struct Reader: App {
    var body: some Scene {
        WindowGroup {
            Library()
                .frame(minWidth: 700, minHeight: 450)
        }
        .defaultSize(width: 990, height: 680)
    }
}

final class Session: ObservableObject {
    var projectName = "Book"
    @Published var exporting = false
    @Published var history = [Int]()
    var excerpts = [Int: String]()
    @Published var hits = [Book.Hit]() {
        didSet { excerpts = Dictionary(uniqueKeysWithValues: hits.map { ($0.index, $0.excerpt) }) }
    }
    @Published var opening: Task<Void, Never>?
    @Published var showOCR = false
    @Published var searching = false
    @Published var columns = NavigationSplitViewVisibility.all
    var chapters = Chapters()
    @Published var collapsed = Set<Int>()

    var usesOutline: Bool { pdf != nil || book?.isDjVu == true }

    func navigate(to i: Int) {
        guard book?.topics.indices.contains(i) == true else { return }
        selectedRow = usesOutline ? contents.firstIndex { $0.index == i } : i
        if let row = selectedRow { collapsed.subtract(chapters.ancestors[row]) }
        query = ""
        selection = i
    }

    func toggle(_ i: Int) {
        if collapsed.remove(i) == nil {
            if let row = selectedRow, chapters.ancestors[row].contains(i) {
                if !usesOutline { sidebarSelection = i } else { selectedRow = nil }
            }
            collapsed.insert(i)
        }
    }

    var pdf: PDFDocument?
    var contents = [Book.Topic]()
    @Published var selectedRow: Int?

    var sidebarSelection: Int? {
        get { query.isEmpty ? selectedRow : selection }
        set {
            guard let row = newValue else { return }
            if query.isEmpty {
                guard contents.indices.contains(row) else { return }
                selectedRow = row
                selection = contents[row].index
            } else {
                selection = row
            }
        }
    }
    @Published var book: Book?
    @Published var selection: Int?
    @Published var query = ""
    @Published var error: String?
    @Published var size: CGFloat = 16
    @Published var monospaced = false

}

// PDFKit and the sidebar consume arrows before SwiftUI shortcuts see them.
// Scope the monitor to the reader window and leave text editing to AppKit.
private struct PageKeys: NSViewRepresentable {
    let session: Session

    final class Monitor: NSView {
        var session: Session?
        private var token: Any?
        private weak var focusedBook: Book?

        override var acceptsFirstResponder: Bool { true }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            focusNewBook()
        }

        func focusNewBook() {
            guard let window, let book = session?.book, book !== focusedBook else { return }
            // Let SwiftUI finish installing the sidebar and its default text field.
            // Only take focus on a new document so Command-F and clicks still work.
            DispatchQueue.main.async { [weak self, weak window, weak book] in
                guard let self, let window, let book, self.window === window,
                      self.session?.book === book, self.focusedBook !== book else { return }
                if window.makeFirstResponder(self) { self.focusedBook = book }
            }
        }

        override func viewWillMove(toWindow window: NSWindow?) {
            super.viewWillMove(toWindow: window)
            if let token { NSEvent.removeMonitor(token) }
            token = nil
            guard let window else { return }
            token = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self, weak window] event in
                guard let window, event.window === window, window.isKeyWindow,
                      (window.firstResponder as? NSTextView)?.isEditable != true,
                      let session = self?.session, let current = session.selection,
                      let delta = PageKeys.step(event) else { return event }
                session.navigate(to: current + delta)
                return nil
            }
        }
    }

    static func step(_ event: NSEvent) -> Int? {
        guard event.modifierFlags.isDisjoint(with: [.command, .control, .option, .shift]) else { return nil }
        switch event.specialKey {
        case .downArrow, .rightArrow, .pageDown: return 1
        case .upArrow, .leftArrow, .pageUp: return -1
        default: return nil
        }
    }

    func makeNSView(context: Context) -> Monitor { Monitor() }
    func updateNSView(_ view: Monitor, context: Context) {
        view.session = session
        view.focusNewBook()
    }
}

struct Library: View {
    @StateObject private var session = Session()
    @FocusState private var searchFocused: Bool
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("pdfAppearance") private var pdfAppearance = PDFAppearance.automatic

    private var darkPDF: Bool { pdfAppearance.isDark(in: colorScheme) }

    private var matches: [Int] {
        guard session.book != nil else { return [] }
        if session.query.isEmpty {
            return session.chapters.visible(collapsed: session.collapsed)
        }
        return session.hits.map(\.index)
    }

    private func load(_ url: URL) {
        session.opening?.cancel()
        session.opening = nil
        guard ["djv", "djvu"].contains(url.pathExtension.lowercased()) else {
            do { try present(Book(url: url), url: url) }
            catch { session.error = error.localizedDescription }
            return
        }
        session.opening = Task { @MainActor in
            defer { if !Task.isCancelled { session.opening = nil } }
            do {
                let book = try await Task.detached(priority: .userInitiated) { try Book(url: url) }.value
                guard !Task.isCancelled else { return }
                try present(book, url: url)
            } catch {
                if !Task.isCancelled { session.error = error.localizedDescription }
            }
        }
    }

    private func present(_ newBook: Book, url: URL) throws {
        _ = try newBook.text(newBook.topics[0])
        let pdf = newBook.isPDF ? GraphicsDocument.open(url, book: newBook) : nil
        if newBook.isPDF && pdf?.pageCount != newBook.topics.count { throw Book.Failure.unsupportedPDF }
        if newBook.isDjVu { session.size = 16 }
        session.showOCR = false
        session.pdf = pdf
        session.contents = pdf?.contentsRows() ?? newBook.contents
        session.chapters = Chapters(levels: session.contents.map(\.level))
        session.collapsed = session.chapters.branches
        session.history = []
        session.hits = []
        session.projectName = url.deletingPathExtension().lastPathComponent
        session.book = newBook
        session.query = ""
        searchFocused = false
        session.navigate(to: 0)
    }

    private func topicRow(_ topic: Book.Topic, _ i: Int) -> some View {
        let collapsed = session.collapsed.contains(i)
        let branch = session.chapters.branches.contains(i)
        return HStack(spacing: 4) {
            if session.query.isEmpty {
                if branch {
                    Button { session.toggle(i) } label: {
                        Image(systemName: collapsed ? "plus.square" : "minus.square")
                            .frame(width: 20, height: 22).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel((collapsed ? "Expand " : "Collapse ") + topic.title)
                } else {
                    Color.clear.frame(width: 20, height: 1)
                }
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(topic.title).lineLimit(2).fontWeight(branch ? .semibold : .regular)
                if !session.query.isEmpty, let excerpt = session.excerpts[i], !excerpt.isEmpty {
                    Text(verbatim: excerpt).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
            }
        }
        .padding(.leading, session.query.isEmpty ? CGFloat(session.chapters.ancestors[i].count) * 12 : 0)
        .padding(.vertical, 3)
    }

    private func exportMarkdown() {
        guard let book = session.book else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = session.projectName + ".md"
        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
        panel.prompt = "Export Markdown"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        session.exporting = true
        Task { @MainActor in
            defer { session.exporting = false }
            do {
                let data = try await book.markdown()
                try data.write(to: url, options: .atomic)
                NSWorkspace.shared.activateFileViewerSelecting([url])
            } catch {
                session.error = error.localizedDescription
            }
        }
    }

    private func exportSource() {
        guard let book = session.book else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Export IPF"
        let name = session.projectName + ".recovered"
        panel.message = "Choose a location for the new folder “\(name)”. It will contain editable IPF, bitmaps and rebuild instructions."
        guard panel.runModal() == .OK, let parent = panel.url else { return }
        let destination = parent.appendingPathComponent(name, isDirectory: true)
        session.exporting = true
        Task { @MainActor in
            defer { session.exporting = false }
            do {
                try await Task.detached(priority: .userInitiated) {
                    try book.recover(to: destination)
                }.value
                NSWorkspace.shared.activateFileViewerSelecting([destination.appendingPathComponent("book.ipf")])
            } catch {
                session.error = error.localizedDescription
            }
        }
    }

    private func open() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.pdf, UTType(filenameExtension: "inf") ?? .data]
        for ext in ["boo", "djvu", "djv"] {
            panel.allowedContentTypes.append(UTType(filenameExtension: ext) ?? .data)
        }
        if panel.runModal() == .OK, let url = panel.url { load(url) }
    }

    var body: some View {
        NavigationSplitView(columnVisibility: $session.columns) {
            VStack(spacing: 0) {
                HStack {
                    TextField("Search entire book", text: $session.query)
                        .textFieldStyle(.roundedBorder).focused($searchFocused)
                        .onSubmit {
                            if let first = session.hits.first { session.selection = first.index }
                        }
                    if !session.query.isEmpty {
                        Button { session.query = "" } label: {
                            Label("Clear Search", systemImage: "xmark.circle.fill").labelStyle(.iconOnly)
                        }.buttonStyle(.plain)
                    }
                }
                .padding(12)
                .task(id: session.query) {
                    let query = session.query
                    session.hits = []
                    session.searching = false
                    guard !query.isEmpty, let book = session.book else { return }
                    session.searching = true
                    do {
                        try await Task.sleep(nanoseconds: 180_000_000)
                        let results = try await book.search(query)
                        try Task.checkCancellation()
                        session.hits = results
                        session.searching = false
                    } catch { return }
                }
                ScrollViewReader { proxy in
                    List(selection: $session.sidebarSelection) {
                        if session.searching {
                            ProgressView("Searching…").controlSize(.small)
                        } else if !session.query.isEmpty && session.hits.isEmpty {
                            Text("No matching topics").foregroundStyle(.secondary)
                        } else if let book = session.book {
                            if session.query.isEmpty && session.contents.isEmpty {
                                Text("No bookmarks in this PDF").foregroundStyle(.secondary)
                            }
                            Section(session.query.isEmpty ? "Contents" : "Search results") {
                                ForEach(matches, id: \.self) { i in
                                    topicRow(session.query.isEmpty ? session.contents[i] : book.topics[i], i).tag(i).id(i)
                                }
                            }
                        }
                    }
                    .onValueChange(of: session.sidebarSelection) { index in
                        if let index { proxy.scrollTo(index) }
                    }
                    .onValueChange(of: session.query) { query in
                        if query.isEmpty, let i = session.selection {
                            session.navigate(to: i)
                            if let row = session.selectedRow { DispatchQueue.main.async { proxy.scrollTo(row) } }
                        }
                    }
                }
                Divider()
                HStack {
                    Text("\(matches.count) \(session.query.isEmpty ? "visible" : "matches")")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    if session.query.isEmpty && !session.chapters.branches.isEmpty {
                        Button("Expand all") { session.collapsed.removeAll() }
                        Button("Collapse all") {
                            if let row = session.selectedRow, let parent = session.chapters.ancestors[row].first {
                                if !session.usesOutline { session.sidebarSelection = parent }
                                else { session.selectedRow = nil }
                            }
                            session.collapsed = session.chapters.branches
                        }
                    }
                }.buttonStyle(.borderless).controlSize(.small).padding(10)
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 275, max: 420)
        } detail: {
            if let book = session.book, let i = session.selection, book.topics.indices.contains(i) {
                if let pdf = session.pdf {
                    PDFPageView(document: pdf, dark: darkPDF, index: i, size: session.size, query: session.query) { target in
                        guard session.pdf === pdf, let old = session.selection, old != target else { return }
                        session.history.append(old)
                        session.navigate(to: target)
                    }.id(ObjectIdentifier(pdf)).id(darkPDF)
                } else if book.isDjVu && !session.showOCR && session.query.isEmpty {
                    DjVuPage(book: book, index: i, size: session.size, dark: darkPDF)
                        .id(ObjectIdentifier(book)).id(i)
                } else {
                    Page(book: book, index: i, size: session.size, mono: session.monospaced, query: session.query)
                        .environment(\.openURL, OpenURLAction { url in
                            guard url.scheme == "inf-topic", let dest = Int(url.lastPathComponent),
                                  book.topics.indices.contains(dest) else { return .discarded }
                            if i != dest { session.history.append(i) }
                            session.navigate(to: dest)
                            return .handled
                        })
                        .id(i)
                }
            } else {
                Button("Open a book…", action: open)
            }
        }
        .overlay {
            if session.opening != nil {
                ProgressView("Opening DjVu…").padding().background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
            }
        }
        .background(PageKeys(session: session).frame(width: 0, height: 0))
        .navigationTitle(session.book?.title ?? "crxview")
        .toolbar {
            Button {
                session.columns = .all
                DispatchQueue.main.async { searchFocused = true }
            } label: {
                Label("Search Book", systemImage: "magnifyingglass")
            }.keyboardShortcut("f")
            Button {
                if let previous = session.history.popLast() { session.navigate(to: previous) }
            } label: {
                Label("Back to Reference", systemImage: "arrow.uturn.backward")
            }.disabled(session.history.isEmpty).keyboardShortcut(.leftArrow)
            Menu {
                Button("Export Markdown…", action: exportMarkdown)
                    .keyboardShortcut("m", modifiers: [.command, .shift])
                Button("Export IPF…", action: exportSource)
                    .keyboardShortcut("e", modifiers: [.command, .shift])
                    .disabled(session.book?.isBookManager != false || session.book?.isDjVu == true || session.pdf != nil)
            } label: {
                Label("Export", systemImage: "square.and.arrow.up")
            }
            .help("Export Markdown or an editable IPF project")
            .disabled(session.book == nil || session.exporting)
            Button(action: open) { Label("Open Book", systemImage: "folder") }
                .keyboardShortcut("o")
            Button { session.navigate(to: (session.selection ?? 0) - 1) } label: {
                Label("Previous Topic", systemImage: "chevron.left")
            }.disabled((session.selection ?? 0) <= 0).keyboardShortcut("[")
            Button { session.navigate(to: (session.selection ?? -1) + 1) } label: {
                Label("Next Topic", systemImage: "chevron.right")
            }.disabled((session.selection ?? -1) + 1 >= (session.book?.topics.count ?? 0)).keyboardShortcut("]")
            if session.book?.isDjVu == true {
                Toggle(isOn: $session.showOCR) { Label("Show OCR text", systemImage: "text.viewfinder") }
                    .help("Switch between the page and its embedded text")
                    .disabled(!session.query.isEmpty)
            }
            if session.pdf != nil || session.book?.isDjVu == true {
                Menu {
                    Picker("Page Appearance", selection: $pdfAppearance) {
                        ForEach(PDFAppearance.allCases, id: \.self) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }.pickerStyle(.inline)
                } label: {
                    Label("Page Appearance", systemImage: "circle.lefthalf.filled")
                }
                .help("Page Appearance — \(pdfAppearance.rawValue)")
            } else {
                Toggle(isOn: $session.monospaced) { Label("Monospaced Text", systemImage: "textformat.abc") }
                    .help("Use a fixed-width font for the entire topic")
            }
            Button { session.size -= 1 } label: { Label("Smaller", systemImage: "textformat.size.smaller") }
                .disabled(session.size <= 11).keyboardShortcut("-")
            Button { session.size += 1 } label: { Label("Larger", systemImage: "textformat.size.larger") }
                .disabled(session.size >= 32).keyboardShortcut("=")
        }
        .onAppear {
            if session.book == nil, session.opening == nil,
               let guide = Bundle.main.url(forResource: "README", withExtension: "inf") {
                load(guide)
            }
        }
        .onOpenURL { load($0) }
        .alert("crxview", isPresented: Binding(get: { session.error != nil },
            set: { if !$0 { session.error = nil } })) {
            Button("OK") { session.error = nil }
        } message: { Text(session.error ?? "") }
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
                            EmbeddedImage(book: book, offset: offset)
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
        .background(Color(nsColor: .textBackgroundColor))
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
