import SwiftUI
import PDFKit
import UniformTypeIdentifiers

@main
struct IPadReader: App {
    var body: some Scene {
        WindowGroup { Reader() }
    }
}

// Keep a private copy while the engine and PDFKit need random access.
private final class Document {
    let book: Book
    let pdf: PDFDocument?
    let contents: [Book.Topic]
    let thumbnails: ThumbnailLoader
    private let directory: URL?

    private static func contents(for book: Book, pdf: PDFDocument?) -> [Book.Topic] {
        if let pdf {
            guard let root = pdf.outlineRoot else { return [] }
            var entries = [Book.Topic]()
            var seen = Set<ObjectIdentifier>()
            func visit(_ parent: PDFOutline, level: Int) {
                guard level <= 64, seen.insert(ObjectIdentifier(parent)).inserted else { return }
                for i in 0..<parent.numberOfChildren {
                    guard let node = parent.child(at: i) else { continue }
                    let destination = node.destination ?? (node.action as? PDFActionGoTo)?.destination
                    if let page = destination?.page {
                        let index = pdf.index(for: page)
                        if book.topics.indices.contains(index) {
                            entries.append(Book.Topic(index: index, title: node.label ?? "Page \(index + 1)",
                                                      hidden: false, level: level))
                        }
                    }
                    visit(node, level: level + 1)
                }
            }
            visit(root, level: 1)
            return entries
        }
        if book.isDjVu {
            var count = 0
            guard let handle = book.handle, inf_bookmarks(handle, &count) != nil, count > 0 else { return [] }
        }
        return book.contents.filter { !$0.hidden && book.topics.indices.contains($0.index) }
    }


    init(_ url: URL, bundled: Bool) throws {
        let local: URL
        if bundled {
            directory = nil
            local = url
        } else {
            guard ["inf", "hlp", "boo", "djvu", "djv", "pdf"].contains(url.pathExtension.lowercased())
            else { throw CocoaError(.fileReadUnsupportedScheme) }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
            directory = folder
            local = folder.appending(path: url.lastPathComponent)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
            var error: NSError?
            var copied: Result<Void, Error>?
            NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &error) { source in
                copied = Result { try FileManager.default.copyItem(at: source, to: local) }
            }
            do {
                if let error { throw error }
                guard let copied else { throw CocoaError(.fileReadUnknown) }
                try copied.get()
            } catch {
                try? FileManager.default.removeItem(at: folder)
                throw error
            }
        }
        do {
            let loaded = try Book(url: local)
            guard !loaded.topics.isEmpty else { throw Book.Failure.malformed }
            book = loaded
            pdf = loaded.isPDF ? loaded.nativePDF ?? PDFDocument(url: local) : nil
            if loaded.isPDF && pdf == nil { throw Book.Failure.unsupportedPDF }
            contents = Self.contents(for: loaded, pdf: pdf)
            thumbnails = ThumbnailLoader(pdfURL: loaded.isPDF ? local : nil)
        } catch {
            if let directory { try? FileManager.default.removeItem(at: directory) }
            throw error
        }
    }

    deinit {
        if let directory { try? FileManager.default.removeItem(at: directory) }
    }
}

// Keep PDFKit thumbnail work off the main thread and separate from the live PDFView.
private actor ThumbnailLoader {
    private let pdfURL: URL?
    private var pdf: PDFDocument?
    private let cache = NSCache<NSNumber, UIImage>()

    init(pdfURL: URL?) {
        self.pdfURL = pdfURL
        cache.totalCostLimit = 12 * 1024 * 1024
    }

    func image(for book: Book, index: Int) async -> UIImage? {
        let key = NSNumber(value: index)
        if let image = cache.object(forKey: key) { return image }
        guard !Task.isCancelled else { return nil }
        let size = CGSize(width: 240, height: 312)
        let image: UIImage?
        if let pdfURL {
            if pdf == nil { pdf = PDFDocument(url: pdfURL) }
            image = pdf?.page(at: index)?.thumbnail(of: size, for: .cropBox)
        } else {
            guard let scan = await DjVuDecoder.shared.render(book, index), !Task.isCancelled else { return nil }
            image = UIImage(cgImage: scan).preparingThumbnail(of: size)
        }
        if let image, let cg = image.cgImage {
            cache.setObject(image, forKey: key, cost: cg.bytesPerRow * cg.height)
        }
        return image
    }
}

private struct ThumbnailRow: View {
    let document: Document
    let index: Int
    let dark: Bool
    @State private var image: UIImage?

    var body: some View {
        let book = document.book
        VStack(spacing: 6) {
            if document.pdf != nil || book.isDjVu {
                Group {
                    if let image {
                        Image(uiImage: image).resizable().scaledToFit().nightPaper(dark)
                    } else {
                        Image(systemName: "doc").foregroundStyle(.secondary)
                    }
                }
                .frame(width: 120, height: 156)
                .task {
                    // Skip expensive decodes for rows that scroll past quickly.
                    try? await Task.sleep(for: .milliseconds(150))
                    guard !Task.isCancelled else { return }
                    image = await document.thumbnails.image(for: book, index: index)
                }
            } else {
                Page(book: book, index: index, size: 17, mono: false, query: "")
                    .frame(width: 600, height: 780)
                    .background(Color(uiColor: .systemBackground))
                    .environment(\.colorScheme, dark ? .dark : .light)
                    .scaleEffect(0.2)
                    .frame(width: 120, height: 156)
                    .clipped()
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            Text("Page \(index + 1)").font(.caption.monospacedDigit())
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Page \(index + 1)")
        .accessibilityIdentifier("thumbnail-\(index)")
    }
}

private struct PDFPage: UIViewRepresentable {
    let pdf: PDFDocument
    let index: Int

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        // The night filter also reverses the margins around the paper.
        view.backgroundColor = .white
        view.displayMode = .singlePage
        view.autoScales = true
        view.document = pdf
        return view
    }

    func updateUIView(_ view: PDFView, context: Context) {
        if let page = pdf.page(at: index), view.currentPage !== page { view.go(to: page) }
    }
}

// Keep swipe recognition separate so vertical turns can respect scroll boundaries.
private struct TurningPage<Content: View>: UIViewControllerRepresentable {
    let index: Int
    let scheme: ColorScheme
    let curls: Bool
    let turn: (Int) -> Void
    @ViewBuilder let content: () -> Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var turn: ((Int) -> Void)?
        private lazy var swipes = [UISwipeGestureRecognizer.Direction.left, .right, .up, .down].map { direction in
            let swipe = UISwipeGestureRecognizer(target: self, action: #selector(swiped(_:)))
            swipe.direction = direction
            swipe.delegate = self
            swipe.cancelsTouchesInView = false
            return swipe
        }

        func install(on view: UIView) {
            let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
            tap.delegate = self
            tap.cancelsTouchesInView = false
            view.addGestureRecognizer(tap)
            for swipe in swipes { view.addGestureRecognizer(swipe) }
        }

        @objc private func tapped(_ tap: UITapGestureRecognizer) {
            guard let view = tap.view else { return }
            turn?(tap.location(in: view).x < view.bounds.midX ? -1 : 1)
        }

        func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard touch.type == .direct || touch.type == .pencil else { return false }
            if gesture is UITapGestureRecognizer {
                var view = touch.view
                while let current = view, current !== gesture.view {
                    if current is UIControl { return false }
                    if let pdf = current as? PDFView {
                        let point = touch.location(in: pdf)
                        if let page = pdf.page(for: point, nearest: false),
                           page.annotation(at: pdf.convert(point, to: page)) != nil { return false }
                    }
                    view = current.superview
                }
                return true
            }
            guard let swipe = gesture as? UISwipeGestureRecognizer else { return false }
            // Check at touch-down so scrolling to an edge never also turns the page.
            var view = touch.view
            while let current = view {
                if let scroll = current as? UIScrollView, scroll.isScrollEnabled {
                    let inset = scroll.adjustedContentInset
                    switch swipe.direction {
                    case .up:
                        if scroll.contentOffset.y + scroll.bounds.height < scroll.contentSize.height + inset.bottom - 1 {
                            return false
                        }
                    case .down:
                        if scroll.contentOffset.y > -inset.top + 1 { return false }
                    default:
                        if scroll.contentSize.width + inset.left + inset.right > scroll.bounds.width + 1 {
                            return false
                        }
                    }
                }
                view = current.superview
            }
            return true
        }

        func gestureRecognizer(_ gesture: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            other is UIPanGestureRecognizer && !(other is UIScreenEdgePanGestureRecognizer)
        }

        @objc private func swiped(_ swipe: UISwipeGestureRecognizer) {
            turn?(swipe.direction == .left || swipe.direction == .up ? 1 : -1)
        }

        var index: Int?
        var turning = false
        var pending: TurningPage?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIViewController(context: Context) -> UIPageViewController {
        let controller = UIPageViewController(transitionStyle: .pageCurl, navigationOrientation: .horizontal)
        context.coordinator.install(on: controller.view)
        return controller
    }

    func updateUIViewController(_ controller: UIPageViewController, context: Context) {
        context.coordinator.turn = turn
        display(in: controller, state: context.coordinator)
    }

    private func display(in controller: UIPageViewController, state: Coordinator) {
        // UIKit cannot start a second curl before the first one finishes.
        guard !state.turning else { state.pending = self; return }
        let previous = state.index
        // Keep the curl snapshots and the exposed area behind them opaque.
        controller.overrideUserInterfaceStyle = scheme == .light ? .light : .dark
        controller.view.backgroundColor = .systemBackground
        let page = content().background(Color(uiColor: .systemBackground)).environment(\.colorScheme, scheme)
        let dark = scheme == .dark
        if previous == index, controller.isDoubleSided == dark,
           let host = controller.viewControllers?.first as? UIHostingController<AnyView> {
            host.overrideUserInterfaceStyle = scheme == .light ? .light : .dark
            host.rootView = AnyView(page)
            return
        }
        let host = UIHostingController(rootView: AnyView(page))
        host.overrideUserInterfaceStyle = scheme == .light ? .light : .dark
        host.view.backgroundColor = .systemBackground
        host.view.isOpaque = true
        let delta = index - (previous ?? index)
        state.index = index
        let animate = abs(delta) == 1 && curls && !reduceMotion && controller.view.window != nil
        state.turning = animate
        // UIKit's translucent white reverse flashes across dark documents.
        controller.isDoubleSided = dark
        var sheets: [UIViewController] = [host]
        if dark && animate {
            let reverse = UIViewController()
            reverse.view.backgroundColor = UIColor(white: 0.16, alpha: 1)
            sheets.append(reverse)
        }
        controller.setViewControllers(sheets, direction: delta < 0 ? .reverse : .forward,
                                      animated: animate) { [weak controller] _ in
            state.turning = false
            let pending = state.pending
            state.pending = nil
            if let controller { pending?.display(in: controller, state: state) }
        }
    }
}

private enum Appearance: String, CaseIterable {
    case automatic = "Automatic", light = "Light", dark = "Dark"

    case lightPages = "Dark Interface, Light Pages"

    var scheme: ColorScheme? {
        switch self {
        case .automatic: nil
        case .light: .light
        case .dark, .lightPages: .dark
        }
    }
}

extension View {
    // Reverse ink and paper, rotate hues back and soften the contrast.
    @ViewBuilder func nightPaper(_ dark: Bool) -> some View {
        if dark {
            colorInvert().hueRotation(.degrees(180)).contrast(0.78)
        } else {
            self
        }
    }
}

struct Reader: View {
    @AppStorage("pageAppearance") private var appearance = Appearance.automatic
    @Environment(\.colorScheme) private var scheme
    @AppStorage("pdfSpreads") private var pdfSpreads = true
    @AppStorage("djvuSpreads") private var djvuSpreads = true
    @AppStorage("openDjVuOnPageTwo") private var openDjVuOnPageTwo = false
    @State private var showThumbnails = false
    @State private var separateCover = false
    @AppStorage("booSpreads") private var booSpreads = true
    @AppStorage("pageCurl") private var curls = true
    @State private var landscape = false
    @State private var document: Document?
    @State private var navigation = PageNavigation()
    private var selection: Int? { navigation.index }
    @State private var failure: String?
    @State private var importing = false
    @State private var query = ""
    @State private var hits: [Book.Hit] = []
    @State private var history: [Int] = []
    @State private var size: CGFloat = 17
    @State private var loading = false
    private var book: Book? { document?.book }

    private var stride: Int {
        guard landscape, let book, book.topics.count > 1 else { return 1 }
        if book.isPDF { return pdfSpreads ? 2 : 1 }
        if book.isDjVu { return djvuSpreads ? 2 : 1 }
        return book.isBookManager && booSpreads ? 2 : 1
    }

    private var layout: PageLayout {
        PageLayout(count: book?.topics.count ?? 0, paired: stride == 2, separateCover: separateCover)
    }

    private func destination(_ step: Int) -> Int? {
        selection.flatMap { layout.destination(from: $0, by: step) }
    }

    private func turn(_ step: Int) {
        guard !loading, !importing, failure == nil, let target = destination(step) else { return }
        navigation = PageNavigation(index: target, isTurn: true)
    }

    @ViewBuilder private func page(_ book: Book, index: Int, paper: ColorScheme) -> some View {
        if let pdf = document?.pdf {
            PDFPage(pdf: pdf, index: index).id(ObjectIdentifier(book))
                .nightPaper(paper == .dark)
        } else if book.isDjVu {
            DjVuPage(book: book, index: index, size: size, dark: paper == .dark).id(index)
        } else {
            Page(book: book, index: index, size: size, mono: false, query: query)
                .id(index)
                .environment(\.openURL, OpenURLAction { url in
                    guard url.scheme == "inf-topic", let target = Int(url.lastPathComponent),
                          book.topics.indices.contains(target) else { return .discarded }
                    if index != target { history.append(index) }
                    navigation.selection = target
                    return .handled
                })
        }
    }

    private var settings: some View {
        Menu("Settings", systemImage: "gearshape") {
            Section("Page Appearance") {
                Picker("Page Appearance", selection: $appearance) {
                    ForEach(Appearance.allCases, id: \.self) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }.pickerStyle(.inline)
            }
            Section("Two Pages in Landscape") {
                Toggle("PDF", isOn: $pdfSpreads)
                Toggle("DjVu", isOn: $djvuSpreads)
                Toggle("BookManager Topics", isOn: $booSpreads)
            }
            Section {
                Toggle("Open DjVu on Page 2", isOn: $openDjVuOnPageTwo)
                Toggle("Page Curl", isOn: $curls)
            }
        }
    }

    var body: some View {
        NavigationSplitView {
            ScrollViewReader { proxy in
                List(selection: $navigation.selection) {
                    if query.isEmpty, let document {
                        if showThumbnails {
                            ForEach(document.book.topics.indices, id: \.self) { index in
                                ThumbnailRow(document: document, index: index,
                                             dark: appearance != .lightPages && scheme == .dark)
                                    .tag(index)
                                    .id(index)
                            }
                        } else {
                            // Different outline entries may point to the same page.
                            ForEach(document.contents.indices, id: \.self) { row in
                                let topic = document.contents[row]
                                Text(topic.title)
                                    .padding(.leading, CGFloat(max(0, topic.level - 1)) * 14)
                                    .tag(topic.index)
                            }
                        }
                    } else if let book {
                        ForEach(hits, id: \.index) { hit in
                            VStack(alignment: .leading) {
                                Text(book.topics[hit.index].title)
                                Text(hit.excerpt).font(.caption).lineLimit(3)
                            }.tag(hit.index)
                        }
                    }
                }
                .id(book.map(ObjectIdentifier.init))
                .onChange(of: showThumbnails && query.isEmpty ? selection : nil, initial: true) {
                    if showThumbnails, query.isEmpty, let selection {
                        proxy.scrollTo(selection)
                    }
                }
            }
            .safeAreaInset(edge: .top) {
                if query.isEmpty, let document, !document.contents.isEmpty {
                    Picker("Sidebar", selection: $showThumbnails) {
                        Text("Contents").tag(false)
                        Text("Thumbnails").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal)
                    .padding(.vertical, 6)
                    .background(.bar)
                }
            }
            .navigationTitle(book?.title ?? "crxview")
            .searchable(text: $query, prompt: "Search this book")
            .task(id: query) {
                hits = []
                guard !query.isEmpty, let book else { return }
                do {
                    try await Task.sleep(for: .milliseconds(300))
                    let matches = try await book.search(query)
                    try Task.checkCancellation()
                    hits = matches.filter { book.topics.indices.contains($0.index) }
                } catch is CancellationError {} catch { failure = error.localizedDescription }
            }
        } detail: {
            Group {
                if let book, let index = selection, book.topics.indices.contains(index) {
                    let paper: ColorScheme = appearance == .lightPages ? .light : scheme
                    let number = layout.spread(index)
                    let pages = layout.pages(at: index)
                    let first = pages.lowerBound
                    let last = pages.upperBound - 1
                    TurningPage(index: number, scheme: paper, curls: curls && navigation.isTurn, turn: turn) {
                        HStack(spacing: 0) {
                            page(book, index: first, paper: paper)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .clipped()
                            if last > first {
                                Divider()
                                page(book, index: last, paper: paper)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                    .clipped()
                            }
                        }
                    }
                    .id(stride)
                } else {
                    ContentUnavailableView("Select a topic", systemImage: "book")
                }
            }
            .id(book.map(ObjectIdentifier.init))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Button("Open book", systemImage: "folder") { importing = true }
                    .keyboardShortcut("o")
                settings
                Button("Back", systemImage: "arrow.uturn.backward") { navigation.selection = history.popLast() }
                    .disabled(history.isEmpty)
                if let index = selection, let book {
                    if book.isPDF || book.isDjVu || book.isBookManager {
                        let pages = layout.pages(at: index)
                        let first = pages.lowerBound + 1
                        let last = pages.upperBound
                        Text(first == last ? "\(first) / \(book.topics.count)" : "\(first)–\(last) / \(book.topics.count)")
                            .monospacedDigit().accessibilityIdentifier("pageRange")
                    }
                    Button("Previous", systemImage: "chevron.left") { turn(-1) }
                        .disabled(destination(-1) == nil)
                    Button("Next", systemImage: "chevron.right") { turn(1) }
                        .disabled(destination(1) == nil)
                    if !book.isPDF {
                        Menu("Size", systemImage: "textformat.size") {
                            Button("Larger") { size = min(size + 2, 48) }
                            Button("Smaller") { size = max(size - 2, 12) }
                            Button("Reset") { size = 17 }
                        }
                    }
                }
            }
        }
        .onGeometryChange(for: Bool.self) { geometry in
            geometry.size.width > geometry.size.height
        } action: { landscape = $0 }
        .preferredColorScheme(appearance.scheme)
        .overlay { if loading { ProgressView("Opening book…").padding().background(.regularMaterial) } }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.data]) { result in
            do { open(try result.get()) } catch { failure = error.localizedDescription }
        }
        .onOpenURL { open($0) }
        .onAppear {
#if targetEnvironment(simulator)
            for name in ["pages.pdf", "bundle.djvu", "single.djv", "sample.boo"] where CommandLine.arguments.contains("--preview-" + name) {
                open(URL.documentsDirectory.appending(path: name))
                return
            }
#endif
            if document == nil, !loading, let url = Bundle.main.url(forResource: "README", withExtension: "inf") {
                open(url, bundled: true)
            }
        }
        .alert("crxview", isPresented: Binding(get: { failure != nil },
            set: { if !$0 { failure = nil } })) {
            Button("OK") { failure = nil }
        } message: { Text(failure ?? "") }
    }

    @State private var request = UUID()

    private func open(_ url: URL, bundled: Bool = false) {
        let token = UUID()
        request = token
        loading = true
        Task {
            defer { if request == token { loading = false } }
            do {
                let loaded = try await Task.detached { try Document(url, bundled: bundled) }.value
                guard request == token else { return }
                let book = loaded.book
                let skip = openDjVuOnPageTwo && book.isDjVu && book.topics.count > 1
                let first = skip ? book.topics[1] : (book.topics.first(where: { !$0.hidden }) ?? book.topics[0])
                separateCover = skip
                query = ""
                history = []
                showThumbnails = loaded.contents.isEmpty
                document = loaded
                navigation.selection = first.index
                if CommandLine.arguments.contains("--smoke-test") {
                    let text = try book.text(first)
                    let blocks = try book.blocks(first)
                    guard blocks.contains(where: { !$0.links.isEmpty }),
                          try await !book.search("sidebar").isEmpty else { throw Book.Failure.malformed }
                    let docs = URL.documentsDirectory
                    let imported = try Document(docs.appending(path: "copy.inf"), bundled: false)
                    let pdf = try Document(docs.appending(path: "pages.pdf"), bundled: false)
                    let scan = try Document(docs.appending(path: "bundle.djvu"), bundled: false)
                    guard imported.book.topics.count == book.topics.count, pdf.pdf?.pageCount == 2,
                          scan.book.isDjVu, scan.book.topics.count == 2,
                          await DjVuDecoder.shared.render(scan.book, 0) != nil else {
                        throw Book.Failure.malformed
                    }
                    let result = "\(book.topics.count) topics\n\(first.title)\n\(text)"
                    try result.write(to: URL.documentsDirectory.appending(path: "result.txt"),
                                     atomically: true, encoding: .utf8)
                }
            } catch {
                if request == token { failure = error.localizedDescription }
            }
        }
    }
}
