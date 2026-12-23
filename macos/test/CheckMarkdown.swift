import SwiftUI

func checkMarkdown(_ book: Book, url: URL) async throws {
    let document = try MarkdownDocument(book: book, url: url)
    let sections = document.sections
    precondition(sections.count == book.topics.count)
    let source = try Data(contentsOf: url)
    let exported = try await book.markdown()
    precondition(exported == source)

    if url.lastPathComponent == "Markdown.md" {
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
