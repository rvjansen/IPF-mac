import Foundation

@main struct CheckBookManager {
    static func main() async throws {
        let directory = URL(fileURLWithPath: CommandLine.arguments[1])
        let books = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension.lowercased() == "boo" }
        precondition(!books.isEmpty)
        let expected = ["ELBDGX00": 56, "ELBECX01": 45, "ELBEGX00": 166, "ELBGIM02": 72,
                        "ELBIPX04": 40, "ELBPGX04": 329, "ELBPRX04": 1102]
        for url in books.sorted(by: { $0.path < $1.path }) {
            let book = try Book(url: url)
            precondition(book.isBookManager && !book.title.isEmpty)
            var links = 0
            var empty = [String]()
            for topic in book.topics {
                let blocks = try book.blocks(topic)
                if blocks.isEmpty { empty.append(topic.title) }
                for block in blocks {
                    for link in block.links {
                        precondition(book.topics.indices.contains(link.target))
                        precondition(!link.range.isEmpty && link.range.upperBound <= block.text.utf8.count)
                        precondition(String(bytes: Array(block.text.utf8)[link.range], encoding: .utf8) != nil)
                        links += 1
                    }
                }
            }
            print(url.lastPathComponent, book.topics.count, "topics,", links, "links,", empty.count, "empty", empty.prefix(3))
            if url.lastPathComponent.uppercased() == "ELBECX01.BOO" {
                precondition(book.title.contains("Supporting CICS/IMS Subsystem Guide"))
                let notices = try book.blocks(book.topics[2])
                precondition(notices.contains { $0.text.contains("┌─── Note") })
                precondition(notices.flatMap(\.links).contains { $0.target == 5 })
                precondition(empty == ["Part 3. Appendixes"])
            }
            if let count = expected[url.deletingPathExtension().lastPathComponent.uppercased()] {
                precondition(book.topics.count == count && links > 0)
                precondition(book.topics.first?.title == "Title Page")
                precondition(book.topics.contains { $0.level > 1 })
                let hits = try await book.search("Prolog")
                precondition(hits.contains { !$0.excerpt.isEmpty })
            }
        }
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".boo")
        defer { try? FileManager.default.removeItem(at: temp) }
        let data = try Data(contentsOf: books[0])
        for bad in [data.dropLast(4096), Data(repeating: 0, count: 8192)] {
            try bad.write(to: temp)
            do {
                _ = try Book(url: temp)
                preconditionFailure("Accepted malformed book")
            } catch Book.Failure.malformed {}
        }
    }
}
