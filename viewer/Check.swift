import Foundation

@main struct Check {
    static func main() async throws {
        let tree = Chapters(levels: [1, 2, 4, 2, 1, 2])
        precondition(tree.branches == [0, 1, 4])
        precondition(tree.visible(collapsed: tree.branches) == [0, 4])
        precondition(tree.visible(collapsed: [1, 4]) == [0, 1, 3, 4])
        precondition(tree.visible(collapsed: tree.branches.subtracting(tree.ancestors[2])) == [0, 1, 2, 3, 4])
        var count = 0
        for path in CommandLine.arguments.dropFirst() {
            let url = URL(fileURLWithPath: path)
            let book = try Book(url: url)
            let pages = try book.topics.map { try book.text($0) }
            count += pages.count
            var images = Set<Int>()
            var destinations = [Int]()
            for topic in book.topics {
                for block in try book.blocks(topic) {
                    if let image = block.image { images.insert(image) }
                    for link in block.links {
                        precondition(book.topics.indices.contains(link.target))
                        precondition(link.range.upperBound <= block.text.utf8.count)
                        destinations.append(link.target)
                    }
                }
            }
            let widths = try images.map { try book.bitmap(at: $0).width }.sorted()
            if !images.isEmpty || !destinations.isEmpty {
                print(book.title, images.count, "images,", destinations.count, "internal link spans")
            }
            if book.title == "REXX Tips & Tricks, Version 3.60",
               let topic = book.topics.first(where: { $0.title == "Using PMREXX" }) {
                let blocks = try book.blocks(topic)
                let diagram = blocks.first { $0.fixed && $0.text.contains("PMREXX") }
                let rows = diagram?.text.components(separatedBy: "\n") ?? []
                precondition(rows.count == 8 && rows.allSatisfy { $0.count == 58 })
                precondition(rows[2].contains(">>──PMREXX"))
                let hits = try await book.search("pmrexx")
                precondition(hits.contains { book.topics[$0.index].title == topic.title })
                precondition(images.count == 12)
                print("Verified PMREXX diagram alignment and search across", hits.count, "topics")
            }
            switch url.lastPathComponent {
            case "pos1.inf":
                precondition(book.topics[0].title == "Heading 1" && pages[0] == "Text outside of a paragraph")
                let bad = url.deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
                defer { try? FileManager.default.removeItem(at: bad) }
                let data = try Data(contentsOf: url)
                for length in [0, 3, 155, 200] {
                    try data.prefix(length).write(to: bad)
                    do {
                        let truncated = try Book(url: bad)
                        _ = try truncated.text(truncated.topics[0])
                        fatalError("Accepted truncated file")
                    } catch Book.Failure.malformed {}
                }
            case "pos2.inf":
                precondition(pages[0].contains("paragraph, with punctuation"))
            case "pos3.inf":
                precondition(widths == [24, 260, 385, 609, 643])
                precondition(destinations == [1, 1])
                let hits = try await book.search("example of artwork")
                precondition(hits.count == 1 && hits[0].excerpt.contains("example of artwork"))
            case "pos7.inf":
                let parts = try book.blocks(book.topics[1])
                precondition(parts.map(\.fixed) == [false, true, false])
                precondition(parts[1].text.hasPrefix(" Row 1, column 1 Row 1, column 2 Row 1, column 3"))
                precondition(parts[1].text.contains("                 second line"))
                precondition(parts[2].text == "Text after the table.")
            case "Sample.inf":
                precondition(destinations == [2] && widths == [24])
                let chapters = Chapters(levels: book.topics.map(\.level))
                precondition(chapters.visible(collapsed: chapters.branches) == [0, 3])
                precondition(pages.count == 4 && pages[2].contains("┌") && pages[0].contains("Command+O"))
            default: break
            }
        }
        print("Decoded \(count) topics across \(CommandLine.arguments.count - 1) books.")
    }
}
