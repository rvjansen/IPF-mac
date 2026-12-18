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
        return book.topics.indices.filter {
            session.query.isEmpty || book.topics[$0].title.localizedCaseInsensitiveContains(session.query)
        }
    }

    private func load(_ url: URL) {
        do {
            let newBook = try Book(url: url)
            _ = try newBook.text(newBook.topics[0])
            session.book = newBook
            session.query = ""
            session.selection = 0
        } catch { session.error = error.localizedDescription }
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
                List(selection: $session.selection) {
                    if let book = session.book {
                        Section("Contents") {
                            ForEach(matches, id: \.self) { i in
                                let topic = book.topics[i]
                                Text(topic.title).lineLimit(2)
                                    .padding(.leading, CGFloat(max(0, topic.level - 1)) * 12)
                                    .padding(.vertical, 3).tag(i)
                            }
                        }
                    }
                }
                Divider()
                Text("\(matches.count) topics").foregroundStyle(.secondary)
                    .font(.caption).padding(10)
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
            Button { session.query = ""; session.selection = (session.selection ?? 0) - 1 } label: {
                Label("Previous Topic", systemImage: "chevron.left")
            }.disabled((session.selection ?? 0) <= 0).keyboardShortcut("[")
            Button { session.query = ""; session.selection = (session.selection ?? -1) + 1 } label: {
                Label("Next Topic", systemImage: "chevron.right")
            }.disabled((session.selection ?? -1) + 1 >= (session.book?.topics.count ?? 0)).keyboardShortcut("]")
            Toggle(isOn: $session.monospaced) { Label("Monospaced Text", systemImage: "textformat.abc") }
                .help("Use a fixed-width font for tables and diagrams")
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
                Text(verbatim: (try? book.text(book.topics[index])) ?? "Unable to decode this topic.")
                    .font(.system(size: size, design: mono ? .monospaced : .default))
                    .lineSpacing(mono ? 0 : 5)
            }
            .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            .padding(36)
        }
        .background(Color(nsColor: .textBackgroundColor))
    }
}
