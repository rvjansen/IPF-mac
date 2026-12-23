import Foundation

@main struct Check {
    static func checkPageSwipes() {
        for step in [-1, 1] {
            let sign = CGFloat(step)
            let vertical = PageSwipe.Result.turn(step, step > 0 ? .fromBottom : .fromTop)
            let sideways = PageSwipe.Result.turn(step, step > 0 ? .fromRight : .fromLeft)
            var swipe = PageSwipe()
            precondition(swipe.discrete(x: 0, y: sign) == vertical)
            precondition(swipe.move(x: 1, y: -10 * sign) == .consume)
            precondition(swipe.move(x: 0, y: -30 * sign) == vertical)
            precondition(swipe.move(x: 0, y: -60 * sign) == .consume)
            precondition(swipe.momentum == .consume)

            var tall = PageSwipe()
            tall.vertical = false
            precondition(tall.move(x: 1, y: -50 * sign) == .pass)
            precondition(tall.move(x: 90, y: 0) == .pass)
            precondition(tall.momentum == .pass)
            precondition(tall.discrete(x: 0, y: sign) == .pass)

            var wide = PageSwipe()
            wide.horizontal = false
            precondition(wide.discrete(x: sign, y: 0) == .pass)
            precondition(wide.move(x: 0, y: -50 * sign) == vertical)
            var horizontal = PageSwipe()
            precondition(horizontal.discrete(x: sign, y: 0) == sideways)
            precondition(horizontal.move(x: -50 * sign, y: 2) == sideways)
        }
        var diagonal = PageSwipe()
        precondition(diagonal.move(x: 50, y: 45) == .pass)
    }

    static func main() async throws {
        checkPageSwipes()
        let tree = Chapters(levels: [1, 2, 4, 2, 1, 2])
        precondition(tree.branches == [0, 1, 4])
        precondition(tree.visible(collapsed: tree.branches) == [0, 4])
        precondition(tree.visible(collapsed: [1, 4]) == [0, 1, 3, 4])
        precondition(tree.visible(collapsed: tree.branches.subtracting(tree.ancestors[2])) == [0, 1, 2, 3, 4])
        var count = 0
        for path in CommandLine.arguments.dropFirst() {
            let url = URL(fileURLWithPath: path)
            let book = try Book(url: url)
            if book.isMarkdown {
                try await checkMarkdown(book, url: url)
                count += book.topics.count
                continue
            }
            if url.lastPathComponent == "Sample.inf" {
                let loader = ThumbnailLoader(pdfURL: nil)
                let first = await loader.image(for: book, index: 0)
                let again = await loader.image(for: book, index: 0)
                precondition(first?.width == 240 && first?.height == 312 && first === again)
            }
            let b = try Book.Bytes(data: Data(contentsOf: url))
            if ProcessInfo.processInfo.environment["INF_SNAPSHOT"] == "1" {
                let (words, cells) = book.snapshot(b)
                print(book.title.debugDescription, book.codePage, words.debugDescription)
                for topic in book.topics {
                    print(topic.title.debugDescription, topic.hidden, topic.level, cells[topic.index])
                    var automatic = [Int]()
                    let blocks = try book.blocks(topic, onAutoLink: { automatic.append($0) })
                    for block in blocks {
                        print(block.text.debugDescription, block.fixed, block.image ?? -1)
                        for link in block.links { print(link.target, link.range) }
                    }
                    print(automatic)
                }
            }
            let expected = try [b.word(8), b.offset(18), b.word(62), b.offset(64),
                                b.word(72), b.offset(74), b.offset(83)]
            let actual = book.rawRecords.prefix(7).map { Int($0) }
            precondition(actual == expected)
            let pages = try book.topics.map { try book.text($0) }
            try checkNativeAPI(url, book, pages)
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
                let parts = try book.topics.flatMap { try book.blocks($0) }
                precondition(parts.allSatisfy { !$0.imageFit })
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
            case "README.inf":
                let artwork = try book.blocks(book.topics[1]).filter { $0.image != nil }
                precondition(artwork.count == 1 && artwork[0].imageFit && widths == [1880])
                precondition(book.title == "crxview" && pages[0].contains("Command+O"))
                precondition(destinations.contains(1) && pages.last!.contains("Offset relative"))
                precondition(pages.contains { $0.contains("make engine-check") })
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

private func checkNativeAPI(_ url: URL, _ book: Book, _ pages: [String]) throws {
    var status: Int32 = 0
    guard let handle = inf_open(url.path, &status) else { throw Book.Failure.malformed }
    defer { inf_close(handle) }
    precondition(status == 0 && inf_topic_count(handle) == pages.count)
    precondition(inf_code_page(handle) == book.codePage)
    func decode(_ pointer: UnsafePointer<CChar>?) -> String? {
        guard let pointer else { return nil }
        return String(cString: pointer, encoding: book.sourceEncoding)
    }
    for i in pages.indices {
        precondition(decode(inf_topic_title(handle, i)) == book.topics[i].title, "Title \(i) in \(url)")
        precondition(decode(inf_topic_text(handle, i)) == pages[i], "Text \(i) in \(url)")
    }
    precondition(inf_topic_title(handle, pages.count) == nil)
    precondition(inf_topic_text(handle, pages.count) == nil)
}
