import SwiftUI

func checkMarkdown(_ book: Book, url: URL) async throws {
    let document = try MarkdownDocument(book: book, url: url)
    let sections = document.sections
    precondition(sections.count == book.topics.count)
    let source = try Data(contentsOf: url)
    let exported = try await book.markdown()
    precondition(exported == source)

    if url.lastPathComponent == "Markdown.md" {
        let project = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try book.recover(to: project)
        defer { try? FileManager.default.removeItem(at: project) }
        let ipf = try String(contentsOf: project.appendingPathComponent("book.ipf"), encoding: .utf8)
        precondition(ipf.contains(":h2 id=T3.Code and links"))
        try await checkMarkdownRefresh()
        precondition(sections.map { $0.topic.level } == [1, 2, 2, 2])
        precondition(document.target("a-readers-notebook") == 0)
        precondition(document.target("code-and-links") == 2 && document.target("data-1") == 3)
        guard case let .paragraph(first) = sections[0].blocks[0],
              case .quote = sections[0].blocks[1],
              case .item(0, "done", _) = sections[0].blocks[2],
              case .item(0, "todo", _) = sections[0].blocks[3],
              case .item(2, "-", _) = sections[0].blocks[4],
              case let .table(table) = sections[1].blocks[0],
              case let .code("swift", code) = sections[2].blocks[0],
              case .rule = sections[2].blocks[2],
              case let .image(alt, link) = sections[2].blocks[3] else {
            fatalError("Missing Markdown block")
        }
        let links = first.runs.compactMap { $0.link?.absoluteString }
        precondition(links.contains("#code-and-links") && links.contains("https://example.org"))
        for trait in [InlinePresentationIntent.stronglyEmphasized, .emphasized, .strikethrough, .code] {
            precondition(first.runs.contains { $0.inlinePresentationIntent?.contains(trait) == true })
        }
        precondition(table.alignment == [.leading, .trailing, .center])
        precondition(String(table.rows[2][2].characters) == "left | right")
        precondition(code.contains("# Not a heading") && code.hasSuffix("print(title)"))
        precondition(alt == "Sample artwork" && document.localFile(link)?.lastPathComponent == "ide1c.bmp")
        let hits = try await document.search("read bold text")
        precondition(hits.map(\.index) == [0])
        let accent = try await document.search("CAFE")
        precondition(accent.map(\.index) == [1])
        precondition(document.localFile(URL(string: "Markdown.md")!) != nil)
        precondition(document.localFile(URL(string: "../viewer/Reader.bmp")!) == nil)
        precondition(document.localFile(URL(string: "https://example.org/pixel.png")!) == nil)
    }
    print("Verified", sections.count, "Markdown sections in", url.lastPathComponent)
}

private func checkMarkdownRefresh() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = directory.appendingPathComponent("Preview.md")
    try Data("# Start\n## Keep\nOriginal".utf8).write(to: file)
    let original = try MarkdownDocument(book: Book(url: file), url: file)
    let revision = MarkdownRevision(file)
    let updates = Task {
        let (_, edited, first) = try await MarkdownRevision.next(at: file, after: revision)
        precondition(edited.sections.last!.text.contains("Changed"))
        try Data("# Start\n## Added\n## Keep\nReplacement".utf8).write(to: file, options: .atomic)
        let (_, replaced, second) = try await MarkdownRevision.next(at: file, after: first)
        precondition(original.remap(to: replaced)[1] == 2)
        try FileManager.default.moveItem(at: file, to: directory.appendingPathComponent("Preview.md~"))
        try await Task.sleep(for: .milliseconds(700))
        try Data("# Restored\nNew text".utf8).write(to: file)
        let (_, restored, _) = try await MarkdownRevision.next(at: file, after: second)
        precondition(restored.sections.first?.topic.title == "Restored")
    }
    let timeout = Task {
        try await Task.sleep(for: .seconds(10))
        updates.cancel()
    }
    defer { timeout.cancel(); updates.cancel() }
    try Data("# Start\n## Keep\nChanged".utf8).write(to: file)
    try await updates.value
}
