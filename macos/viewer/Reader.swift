import SwiftUI
import PDFKit
import QuartzCore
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

private final class ReaderDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

// Each SwiftUI scene owns a Session. Group its window once, leaving subsequent
// tab moves, merging, and selection to AppKit's standard Window menu.
private struct PublicationWindow: NSViewRepresentable {
    final class Anchor: NSView {
        private weak var attached: NSWindow?

        override func viewDidMoveToWindow() {
            guard let window, attached !== window else { return }
            attached = window
            window.tabbingIdentifier = "crxview.publication"
            window.tabbingMode = .preferred
            let previous = NSApp.orderedWindows.first {
                $0 !== window && $0.tabbingIdentifier == window.tabbingIdentifier && $0.isVisible
            }
            DispatchQueue.main.async { [weak window, weak previous] in
                guard let window else { return }
                if let previous, previous.isVisible, (window.tabbedWindows?.count ?? 1) == 1 {
                    previous.addTabbedWindow(window, ordered: .above)
                }
                window.tabGroup?.selectedWindow = window
                window.makeKeyAndOrderFront(nil)
            }
        }
    }

    func makeNSView(context: Context) -> Anchor { Anchor() }

    func updateNSView(_ view: Anchor, context: Context) {}
}

private struct PublicationActions: FocusedValueKey {
    let open: () -> Void
    let openCopy: (() -> Void)?
    typealias Value = PublicationActions
}

private extension FocusedValues {
    var publicationActions: PublicationActions? {
        get { self[PublicationActions.self] }
        set { self[PublicationActions.self] = newValue }
    }
}

private struct PublicationCommands: Commands {
    @FocusedValue(\.publicationActions) private var actions

    var body: some Commands {
        CommandGroup(after: .newItem) {
            Button("Open…") { actions?.open() }
                .keyboardShortcut("o")
                .disabled(actions == nil)
        }
        CommandGroup(after: .windowArrangement) {
            Button("Detach Tab") {
                NSApp.keyWindow?.moveTabToNewWindow(nil)
            }
            .keyboardShortcut("d", modifiers: [.command, .shift])
            .disabled((NSApp.keyWindow?.tabbedWindows?.count ?? 1) < 2)
            Button("Open Copy in Separate Instance") { actions?.openCopy?() }
                .disabled(actions?.openCopy == nil)
        }
    }
}

@main
struct Reader: App {
    @NSApplicationDelegateAdaptor(ReaderDelegate.self) private var delegate

    var body: some Scene {
        WindowGroup(for: URL.self) { $url in
            Library(publication: $url)
                .frame(minWidth: 700, minHeight: 450)
        }
        .defaultSize(width: 990, height: 680)
        .commands { PublicationCommands() }
    }
}

final class Session: ObservableObject {
    var separateCover = false
    var projectName = "Book"
    @Published var exporting = false
    enum Reference {
        case topic(Int)
        case markdown(URL, Int)
    }
    @Published var history = [Reference]()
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

    @Published var showThumbnails = false
    var thumbnails = ThumbnailLoader(pdfURL: nil)
    var showingContents: Bool { query.isEmpty && !showThumbnails }

    var usesOutline: Bool { pdf != nil || book?.isDjVu == true }

    func navigate(to i: Int, slide: CATransitionSubtype? = nil) {
        guard book?.topics.indices.contains(i) == true else { return }
        selectedRow = usesOutline ? contents.firstIndex { $0.index == i } : i
        if let row = selectedRow { collapsed.subtract(chapters.ancestors[row]) }
        query = ""
        navigation = PageNavigation(index: i, slide: slide)
    }

    func toggle(_ i: Int) {
        if collapsed.remove(i) == nil {
            if let row = selectedRow, chapters.ancestors[row].contains(i) {
                if !usesOutline { sidebarSelection = i } else { selectedRow = nil }
            }
            collapsed.insert(i)
        }
    }

    // A refreshed Markdown book keeps the same scroll view and keyboard focus.
    var documentID = UUID()
    var markdownRevision: MarkdownRevision?
    var markdown: MarkdownDocument?
    var pdf: PDFDocument?
    var contents = [Book.Topic]()
    @Published var selectedRow: Int?

    var sidebarSelection: Int? {
        get { showingContents ? selectedRow : selection }
        set {
            guard let row = newValue else { return }
            if showingContents {
                guard contents.indices.contains(row) else { return }
                selectedRow = row
                selection = contents[row].index
            } else if query.isEmpty {
                navigate(to: row)
            } else {
                selection = row
            }
        }
    }
    @Published var book: Book?
    @Published var navigation = PageNavigation()
    var selection: Int? {
        get { navigation.index }
        set { navigation.selection = newValue }
    }
    @Published var query = ""
    @Published var error: String?
    @Published var size: CGFloat = 16
    @Published var monospaced = false

}

// PDFKit and the sidebar consume arrows before SwiftUI shortcuts see them.
// Scope the monitor to the reader window and leave text editing to AppKit.
private struct PageKeys: NSViewRepresentable {
    let session: Session
    let turn: (Int, CATransitionSubtype?) -> Void
    let swipes: Bool

    final class Monitor: NSView {
        var session: Session?
        var turn: ((Int, CATransitionSubtype?) -> Void)?
        var swipes = true
        private var gesture: PageSwipe?

        private func pageSwipe(_ event: NSEvent) -> PageSwipe? {
            guard swipes, bounds.contains(convert(event.locationInWindow, from: nil)),
                  let root = window?.contentView else { return nil }
            var swipe = PageSwipe()
            // PDFKit can report oversized content while fitting a spread.
            if let session, session.pdf != nil, session.size <= 16 { return swipe }
            var view = root.hitTest(root.convert(event.locationInWindow, from: nil))
            while let child = view {
                if let scroll = child as? NSScrollView, let document = scroll.documentView {
                    let viewport = scroll.contentView.bounds
                    if document.frame.width > viewport.width + 1 { swipe.horizontal = false }
                    if document.frame.height > viewport.height + 1 { swipe.vertical = false }
                }
                view = child.superview
            }
            return swipe
        }

        func handleGesture(_ event: NSEvent) -> Bool {
            let result: PageSwipe.Result
            if event.type == .swipe {
                guard let swipe = pageSwipe(event) else { return false }
                result = swipe.discrete(x: event.deltaX, y: event.deltaY)
            } else {
                if !event.momentumPhase.isEmpty { return gesture?.momentum == .consume }
                guard !event.phase.isEmpty else { return false }
                if event.phase.contains(.began) { gesture = pageSwipe(event) }
                if event.phase.contains(.cancelled) {
                    defer { gesture = nil }
                    return gesture?.momentum == .consume
                }
                guard let move = gesture?.move(x: event.scrollingDeltaX, y: event.scrollingDeltaY) else { return false }
                result = move
            }
            if case let .turn(step, edge) = result { turn?(step, edge) }
            return result != .pass
        }

        private var token: Any?
        private var focusedDocument: UUID?

        override var acceptsFirstResponder: Bool { true }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            focusNewBook()
        }

        func focusNewBook() {
            guard let window, let id = session?.documentID, id != focusedDocument else { return }
            // Let SwiftUI finish installing the sidebar and its default text field.
            // Only take focus on a new document so Command-F and clicks still work.
            DispatchQueue.main.async { [weak self, weak window] in
                guard let self, let window, self.window === window,
                      self.session?.documentID == id, self.focusedDocument != id else { return }
                if window.makeFirstResponder(self) { self.focusedDocument = id }
            }
        }

        override func viewWillMove(toWindow window: NSWindow?) {
            super.viewWillMove(toWindow: window)
            if let token { NSEvent.removeMonitor(token) }
            token = nil
            guard let window else { return }
            token = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .swipe, .scrollWheel]) { [weak self, weak window] event in
                guard let window, event.window === window, window.isKeyWindow,
                      (window.firstResponder as? NSTextView)?.isEditable != true,
                      let self, self.session?.selection != nil else { return event }
                guard event.type == .keyDown else {
                    return self.handleGesture(event) ? nil : event
                }
                guard let delta = PageKeys.step(event) else { return event }
                self.turn?(delta, nil)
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
        view.turn = turn
        view.swipes = swipes
        view.focusNewBook()
    }
}

private struct TurningPage<Content: View>: NSViewRepresentable {
    let index: Int
    let scheme: ColorScheme
    let slide: CATransitionSubtype?
    @ViewBuilder let content: () -> Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    final class Coordinator { var index: Int? }
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSHostingView<Content> {
        let view = NSHostingView(rootView: content())
        view.sizingOptions = []
        view.wantsLayer = true
        return view
    }

    func updateNSView(_ view: NSHostingView<Content>, context: Context) {
        let delta = index - (context.coordinator.index ?? index)
        context.coordinator.index = index
        view.appearance = NSAppearance(named: scheme == .light ? .aqua : .darkAqua)
        if delta != 0 {
            view.layer?.removeAnimation(forKey: "transition")
            if let slide, abs(delta) == 1, !reduceMotion, view.window != nil {
                let animation = CATransition()
                animation.type = .push
                animation.subtype = slide
                animation.duration = 0.22
                animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                view.layer?.add(animation, forKey: "transition")
            }
        }
        view.rootView = content()
    }
}

private struct PageEdgeButton: View {
    let forward: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: forward ? "chevron.right" : "chevron.left")
                .font(.title2.bold())
                .frame(width: 32, height: 48)
                .background(.regularMaterial, in: Capsule())
                .opacity(hovering ? 1 : 0)
                .frame(width: 48, height: 120)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel(forward ? "Next Page" : "Previous Page")
    }
}

struct Library: View {
    @Binding var publication: URL?
    @Environment(\.openWindow) private var openWindow
    @StateObject private var session = Session()
    @FocusState private var searchFocused: Bool
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("pdfAppearance") private var pdfAppearance = PDFAppearance.automatic

    @AppStorage("continuousMarkdown") private var continuousMarkdown = true
    @AppStorage("pdfSpreads") private var pdfSpreads = false
    @AppStorage("djvuSpreads") private var djvuSpreads = false
    @AppStorage("booSpreads") private var booSpreads = false
    @AppStorage("pageSwipes") private var swipes = true
    @AppStorage("openDjVuOnPageTwo") private var skipCover = false

    private var layout: PageLayout {
        let book = session.book
        let paired = (book?.isPDF == true && pdfSpreads) ||
            (book?.isDjVu == true && djvuSpreads) ||
            (book?.isBookManager == true && booSpreads)
        return PageLayout(count: book?.topics.count ?? 0, paired: paired, separateCover: session.separateCover)
    }

    private func destination(_ step: Int) -> Int? {
        session.selection.flatMap { layout.destination(from: $0, by: step) }
    }

    private func turn(_ step: Int, slide: CATransitionSubtype? = nil) {
        if let target = destination(step) { session.navigate(to: target, slide: slide) }
    }

    private var darkPDF: Bool { pdfAppearance.isDark(in: colorScheme) }

    @ViewBuilder private func page(_ book: Book, _ i: Int) -> some View {
        if let document = session.markdown {
            MarkdownPage(document: document, index: i, continuous: continuousMarkdown,
                         size: session.size, mono: session.monospaced, query: session.query) { current in
                guard session.book === book, session.selection == i, session.query.isEmpty, i != current else { return }
                session.selectedRow = current
                session.selection = current
            }
            .id(continuousMarkdown ? -1 : i)
            .environment(\.openURL, OpenURLAction { link in
                if ["https", "http", "mailto"].contains(link.scheme?.lowercased() ?? "") {
                    return .systemAction
                }
                if link.scheme == nil, link.host == nil, link.path.isEmpty, let fragment = link.fragment,
                   let target = document.target(fragment) {
                    if i != target { session.history.append(.markdown(document.url, i)) }
                    session.navigate(to: target)
                    return .handled
                }
                if let file = document.localFile(link, userInitiated: true) {
                    if ["md", "markdown"].contains(file.pathExtension.lowercased()) {
                        load(file, fragment: link.fragment, history: session.history + [.markdown(document.url, i)])
                    } else {
                        NSWorkspace.shared.activateFileViewerSelecting([file])
                    }
                    return .handled
                }
                session.error = "Unable to open this link: " + link.absoluteString
                return .discarded
            })
        } else if let pdf = session.pdf {
            PDFPageView(document: pdf, dark: darkPDF, paired: layout.paired, index: i, size: session.size, query: session.query) { target in
                guard session.pdf === pdf, let old = session.selection, layout.spread(old) != layout.spread(target) else { return }
                session.history.append(.topic(old))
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
                    if i != dest { session.history.append(.topic(i)) }
                    session.navigate(to: dest)
                    return .handled
                })
                .id(i)
        }
    }

    private var matches: [Int] {
        guard session.book != nil else { return [] }
        if session.query.isEmpty {
            return session.chapters.visible(collapsed: session.collapsed)
        }
        return session.hits.map(\.index)
    }

    private func back() {
        guard let last = session.history.last else { return }
        switch last {
        case .topic(let index):
            session.history.removeLast()
            session.navigate(to: index)
        case .markdown(let url, let index):
            if session.markdown?.url == url {
                session.history.removeLast()
                session.navigate(to: index)
            } else {
                load(url, section: index, history: Array(session.history.dropLast()))
            }
        }
    }

    private func load(_ url: URL, fragment: String? = nil, section: Int = 0, history: [Session.Reference] = []) {
        session.opening?.cancel()
        session.opening = nil
        guard ["djv", "djvu", "md", "markdown"].contains(url.pathExtension.lowercased()) else {
            do { try present(Book(url: url), url: url) }
            catch { session.error = error.localizedDescription }
            return
        }
        session.opening = Task { @MainActor in
            defer { if !Task.isCancelled { session.opening = nil } }
            do {
                let (book, markdown, revision) = try await Task.detached(priority: .userInitiated) {
                    let revision = MarkdownRevision(url)
                    let book = try Book(url: url)
                    let markdown = book.isMarkdown ? try MarkdownDocument(book: book, url: url) : nil
                    return (book, markdown, revision)
                }.value
                guard !Task.isCancelled else { return }
                try present(book, url: url, markdown: markdown)
                if let markdown {
                    session.markdownRevision = revision
                    session.history = history
                    session.navigate(to: fragment.flatMap(markdown.target) ?? section)
                }
            } catch {
                if !Task.isCancelled { session.error = error.localizedDescription }
            }
        }
    }

    private func refreshMarkdown() async {
        guard let old = session.markdown, let original = session.book,
              let (book, document, revision) = try? await MarkdownRevision.next(
                at: old.url, after: session.markdownRevision),
              !Task.isCancelled, session.book === original else { return }

        let indices = old.remap(to: document)
        func target(_ index: Int) -> Int {
            indices[index] ?? min(index, document.sections.count - 1)
        }
        let current = target(session.selection ?? 0)
        session.history = session.history.map { entry in
            if case let .markdown(url, index) = entry, url == old.url {
                return .markdown(url, target(index))
            }
            return entry
        }
        session.markdownRevision = revision
        session.markdown = document
        session.contents = document.sections.map(\.topic)
        session.chapters = Chapters(levels: session.contents.map(\.level))
        session.collapsed = Set(session.collapsed.compactMap { indices[$0] })
            .intersection(session.chapters.branches)
        session.collapsed.subtract(session.chapters.ancestors[current])
        session.thumbnails = ThumbnailLoader(pdfURL: nil)
        session.hits = []
        session.book = book
        session.selectedRow = current
        session.selection = current
    }

    private struct SearchKey: Equatable {
        let query: String
        let book: ObjectIdentifier?
    }

    private func present(_ newBook: Book, url: URL, markdown: MarkdownDocument? = nil) throws {
        let skip = skipCover && newBook.isDjVu && newBook.topics.count > 1
        _ = try newBook.text(newBook.topics[skip ? 1 : 0])
        let pdf = newBook.isPDF ? GraphicsDocument.open(url, book: newBook) : nil
        if newBook.isPDF && pdf?.pageCount != newBook.topics.count { throw Book.Failure.unsupportedPDF }
        if newBook.isDjVu { session.size = 16 }
        session.showOCR = false
        session.pdf = pdf
        session.markdown = markdown
        session.contents = markdown?.sections.map(\.topic) ?? newBook.sidebarContents(pdf: pdf)
        session.thumbnails = ThumbnailLoader(pdfURL: pdf == nil ? nil : url)
        session.showThumbnails = session.contents.isEmpty
        session.chapters = Chapters(levels: session.contents.map(\.level))
        session.collapsed = markdown == nil ? session.chapters.branches : []
        session.history = []
        session.hits = []
        if publication != url && url != guide { publication = url }
        session.projectName = url.deletingPathExtension().lastPathComponent
        session.documentID = UUID()
        session.book = newBook
        session.query = ""
        searchFocused = false
        session.separateCover = skip
        session.navigate(to: skip ? 1 : 0)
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

    private var guide: URL? {
        Bundle.main.url(forResource: "README", withExtension: "inf")
    }

    private func openCopy() {
        guard let url = publication ?? guide else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.open([url], withApplicationAt: Bundle.main.bundleURL,
                                configuration: configuration) { _, error in
            if let error {
                DispatchQueue.main.async { session.error = error.localizedDescription }
            }
        }
    }

    private func openPublication(_ url: URL) {
        if publication == nil && session.opening == nil {
            publication = url
            load(url)
        } else {
            openWindow(value: url)
        }
    }

    private func open() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.pdf, UTType(filenameExtension: "inf") ?? .data]
        for ext in ["boo", "djvu", "djv", "md", "markdown"] {
            panel.allowedContentTypes.append(UTType(filenameExtension: ext) ?? .data)
        }
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK {
            for url in panel.urls { openPublication(url) }
        }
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
                .task(id: SearchKey(query: session.query, book: session.book.map(ObjectIdentifier.init))) {
                    let query = session.query
                    session.hits = []
                    session.searching = false
                    guard !query.isEmpty, let book = session.book else { return }
                    session.searching = true
                    do {
                        try await Task.sleep(nanoseconds: 180_000_000)
                        let results: [Book.Hit]
                        if let markdown = session.markdown {
                            results = try await markdown.search(query)
                        } else {
                            results = try await book.search(query)
                        }
                        try Task.checkCancellation()
                        session.hits = results
                        session.searching = false
                    } catch { return }
                }
                if session.query.isEmpty && !session.contents.isEmpty {
                    Picker("Sidebar", selection: $session.showThumbnails) {
                        Text("Contents").tag(false)
                        Text("Thumbnails").tag(true)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 6)
                }
                ScrollViewReader { proxy in
                    List(selection: $session.sidebarSelection) {
                        if session.searching {
                            ProgressView("Searching…").controlSize(.small)
                        } else if !session.query.isEmpty && session.hits.isEmpty {
                            Text("No matching topics").foregroundStyle(.secondary)
                        } else if let book = session.book {
                            if session.query.isEmpty && session.showThumbnails {
                                ForEach(book.topics.indices, id: \.self) { i in
                                    Button {
                                        session.navigate(to: i)
                                    } label: {
                                        ThumbnailRow(book: book, index: i, loader: session.thumbnails, dark: darkPDF)
                                    }
                                    .buttonStyle(.plain)
                                    .tag(i).id(i)
                                }
                            } else {
                                Section {
                                    ForEach(matches, id: \.self) { i in
                                        topicRow(session.query.isEmpty || book.isMarkdown ? session.contents[i] : book.topics[i], i).tag(i).id(i)
                                    }
                                } header: {
                                    if !session.query.isEmpty { Text("Search results") }
                                }
                            }
                        }
                    }
                    .id(session.book.map(ObjectIdentifier.init))
                    .onValueChange(of: session.showThumbnails) { _ in
                        if let row = session.sidebarSelection { DispatchQueue.main.async { proxy.scrollTo(row) } }
                    }
                    .onValueChange(of: session.sidebarSelection) { index in
                        if let index { DispatchQueue.main.async { proxy.scrollTo(index) } }
                    }
                    .onValueChange(of: session.query) { query in
                        if query.isEmpty, let i = session.selection {
                            session.navigate(to: i)
                            if let row = session.sidebarSelection { DispatchQueue.main.async { proxy.scrollTo(row) } }
                        }
                    }
                }
                Divider()
                HStack {
                    Group {
                        if session.query.isEmpty && session.showThumbnails {
                            let count = session.book?.topics.count ?? 0
                            Text(count == 1 ? "1 page" : "\(count) pages")
                        } else {
                            Text("\(matches.count) \(session.query.isEmpty ? "visible" : (matches.count == 1 ? "match" : "matches"))")
                        }
                    }.font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    if session.showingContents && !session.chapters.branches.isEmpty {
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
                let pages = layout.pages(at: i)
                TurningPage(index: layout.spread(i), scheme: darkPDF ? .dark : .light,
                            slide: book.isMarkdown && continuousMarkdown ? nil : session.navigation.slide) {
                    if session.pdf != nil || book.isMarkdown {
                        page(book, i)
                    } else {
                        HStack(spacing: 0) {
                            ForEach(pages, id: \.self) { index in
                                if index != pages.lowerBound { Divider() }
                                page(book, index)
                                    .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
                                    .clipped()
                            }
                        }
                    }
                }.id(layout.paired).id(session.documentID)
                .overlay(alignment: .leading) {
                    if destination(-1) != nil { PageEdgeButton(forward: false) { turn(-1) } }
                }
                .overlay(alignment: .trailing) {
                    if destination(1) != nil { PageEdgeButton(forward: true) { turn(1) } }
                }
                .background(PageKeys(session: session, turn: turn, swipes: swipes))
            } else {
                Button("Open a book…", action: open)
            }
        }
        .task(id: session.book.map(ObjectIdentifier.init)) { await refreshMarkdown() }
        .overlay {
            if session.opening != nil {
                ProgressView("Opening document…").padding().background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
            }
        }
        .preferredColorScheme(pdfAppearance.interfaceScheme)
        .navigationTitle(session.markdown?.sections.first?.topic.title ?? session.book?.title ?? "crxview")
        .toolbar {
            Button {
                session.columns = .all
                DispatchQueue.main.async { searchFocused = true }
            } label: {
                Label("Search Book", systemImage: "magnifyingglass")
            }.keyboardShortcut("f")
            Button(action: back) {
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
            Button { turn(-1) } label: {
                Label("Previous Topic", systemImage: "chevron.left")
            }.disabled(destination(-1) == nil).keyboardShortcut("[")
            Button { turn(1) } label: {
                Label("Next Topic", systemImage: "chevron.right")
            }.disabled(destination(1) == nil).keyboardShortcut("]")
            if session.book?.isDjVu == true {
                Toggle(isOn: $session.showOCR) { Label("Show OCR text", systemImage: "text.viewfinder") }
                    .help("Switch between the page and its embedded text")
                    .disabled(!session.query.isEmpty)
            }
            Menu {
                Picker("Page Appearance", selection: $pdfAppearance) {
                    ForEach(PDFAppearance.allCases, id: \.self) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }.pickerStyle(.inline)
                Divider()
                Section("Two Pages") {
                    Toggle("PDF", isOn: $pdfSpreads)
                    Toggle("DjVu", isOn: $djvuSpreads)
                    Toggle("BookManager Topics", isOn: $booSpreads)
                }
                Divider()
                if session.markdown != nil {
                    Toggle("Continuous Markdown", isOn: $continuousMarkdown)
                }
                Toggle("Open DjVu on Page 2", isOn: $skipCover)
                Toggle("Swipe to Turn Pages", isOn: $swipes)
            } label: {
                Label("Reading Settings", systemImage: "gearshape")
            }
            .help("Reading Settings — \(pdfAppearance.rawValue)")
            if session.pdf == nil && session.book?.isDjVu != true {
                Toggle(isOn: $session.monospaced) { Label("Monospaced Text", systemImage: "textformat.abc") }
                    .help("Use a fixed-width font for the entire topic")
            }
            Button { session.size -= 1 } label: { Label("Smaller", systemImage: "textformat.size.smaller") }
                .disabled(session.size <= 11).keyboardShortcut("-")
            Button { session.size += 1 } label: { Label("Larger", systemImage: "textformat.size.larger") }
                .disabled(session.size >= 32).keyboardShortcut("=")
        }
        .background(PublicationWindow())
        .focusedSceneValue(\.publicationActions, PublicationActions(
            open: open, openCopy: session.book == nil ? nil : openCopy))
        .onAppear {
            if session.book == nil, session.opening == nil, let url = publication ?? guide {
                load(url)
            }
        }
        .onOpenURL { openPublication($0) }
        .handlesExternalEvents(preferring: ["*"], allowing: ["*"])
        .alert("crxview", isPresented: Binding(get: { session.error != nil },
            set: { if !$0 { session.error = nil } })) {
            Button("OK") { session.error = nil }
        } message: { Text(session.error ?? "") }
    }
}
