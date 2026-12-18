import Foundation

@main struct Check {
    static func main() throws {
        var count = 0
        for path in CommandLine.arguments.dropFirst() {
            let url = URL(fileURLWithPath: path)
            let book = try Book(url: url)
            let pages = try book.topics.map { try book.text($0) }
            count += pages.count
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
            case "Sample.inf":
                precondition(pages.count == 4 && pages[2].contains("┌") && pages[0].contains("Command+O"))
            default: break
            }
        }
        print("Decoded \(count) topics across \(CommandLine.arguments.count - 1) books.")
    }
}
