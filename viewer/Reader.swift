import SwiftUI
import UniformTypeIdentifiers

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
    var chapters = Chapters()
    @Published var collapsed = Set<Int>()

    func navigate(to i: Int) {
        guard chapters.ancestors.indices.contains(i) else { return }
        collapsed.subtract(chapters.ancestors[i])
        query = ""
        selection = i
    }

    func toggle(_ i: Int) {
        if collapsed.remove(i) == nil {
            if let selected = selection, chapters.ancestors[selected].contains(i) {
                selection = i
            }
            collapsed.insert(i)
        }
    }

    @Published var book: Book?
    @Published var selection: Int?
    @Published var query = ""
    @Published var error: String?
    @Published var size: CGFloat = 16
    @Published var monospaced = false

}

struct Library: View {
    @StateObject private var session = Session()
    private var matches: [Int] {
        guard let book = session.book else { return [] }
        if session.query.isEmpty {
            return session.chapters.visible(collapsed: session.collapsed)
        }
        return book.topics.indices.filter {
            book.topics[$0].title.localizedCaseInsensitiveContains(session.query)
        }
    }

    private func load(_ url: URL) {
        do {
            let newBook = try Book(url: url)
            _ = try newBook.text(newBook.topics[0])
            session.chapters = Chapters(levels: newBook.topics.map(\.level))
            session.collapsed = session.chapters.branches
            session.book = newBook
            session.query = ""
            session.selection = 0
        } catch { session.error = error.localizedDescription }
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
            Text(topic.title).lineLimit(2).fontWeight(branch ? .semibold : .regular)
        }
        .padding(.leading, session.query.isEmpty ? CGFloat(session.chapters.ancestors[i].count) * 12 : 0)
        .padding(.vertical, 3)
    }

    private func open() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "inf") ?? .data]
        if panel.runModal() == .OK, let url = panel.url { load(url) }
    }

    var body: some View {
        NavigationSplitView {
            VStack(spacing: 0) {
                TextField("Filter topics", text: $session.query)
                    .textFieldStyle(.roundedBorder).padding(12)
                ScrollViewReader { proxy in
                    List(selection: $session.selection) {
                        if let book = session.book {
                            Section(session.query.isEmpty ? "Contents" : "Search results") {
                                ForEach(matches, id: \.self) { i in
                                    topicRow(book.topics[i], i).tag(i).id(i)
                                }
                            }
                        }
                    }
                    .onChange(of: session.selection) { index in
                        if let index { proxy.scrollTo(index) }
                    }
                    .onChange(of: session.query) { query in
                        if query.isEmpty, let i = session.selection {
                            session.navigate(to: i)
                            DispatchQueue.main.async { proxy.scrollTo(i) }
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
                            if let i = session.selection {
                                session.selection = session.chapters.ancestors[i].first ?? i
                            }
                            session.collapsed = session.chapters.branches
                        }
                    }
                }.buttonStyle(.borderless).controlSize(.small).padding(10)
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 275, max: 420)
        } detail: {
            if let book = session.book, let i = session.selection, book.topics.indices.contains(i) {
                Page(book: book, index: i, size: session.size, mono: session.monospaced)
                    .id(i)
            } else {
                Button("Open an INF book…", action: open)
            }
        }
        .navigationTitle(session.book?.title ?? "INF Reader")
        .toolbar {
            Button(action: open) { Label("Open Book", systemImage: "folder") }
                .keyboardShortcut("o")
            Button { session.navigate(to: (session.selection ?? 0) - 1) } label: {
                Label("Previous Topic", systemImage: "chevron.left")
            }.disabled((session.selection ?? 0) <= 0).keyboardShortcut("[")
            Button { session.navigate(to: (session.selection ?? -1) + 1) } label: {
                Label("Next Topic", systemImage: "chevron.right")
            }.disabled((session.selection ?? -1) + 1 >= (session.book?.topics.count ?? 0)).keyboardShortcut("]")
            Toggle(isOn: $session.monospaced) { Label("Monospaced Text", systemImage: "textformat.abc") }
                .help("Use a fixed-width font for the entire topic")
            Button { session.size -= 1 } label: { Label("Smaller", systemImage: "textformat.size.smaller") }
                .disabled(session.size <= 11).keyboardShortcut("-")
            Button { session.size += 1 } label: { Label("Larger", systemImage: "textformat.size.larger") }
                .disabled(session.size >= 32).keyboardShortcut("=")
        }
        .onAppear {
            if session.book == nil, let sample = Bundle.main.url(forResource: "Sample", withExtension: "inf") {
                load(sample)
            }
        }
        .onOpenURL { load($0) }
        .alert("Unable to open book", isPresented: Binding(get: { session.error != nil },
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
                        if block.fixed {
                            ScrollView(.horizontal) {
                                Text(verbatim: block.text)
                                    .font(.custom("Menlo-Regular", fixedSize: size))
                                    .kerning(0)
                                    .fixedSize(horizontal: true, vertical: true)
                                    .padding(.bottom, 8)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        } else {
                            Text(verbatim: block.text)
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
