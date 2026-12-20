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
            if url.lastPathComponent.uppercased() == "ELBPRX04.BOO" {
                let markdown = String(decoding: try await book.markdown(), as: UTF8.self)
                precondition(markdown.contains("| Element | Page | Description |"))
                precondition(markdown.contains("| / | 3.3.8 | compute the integer quotient of two rational numbers |"))
                let blocks = try book.topics.flatMap { try book.blocks($0) }
                let tables = blocks.filter { $0.text.contains("│ fl_to_int ") }
                precondition(tables.count == 3)
                for table in tables {
                    let rows = table.text.split(separator: "\n")
                    precondition(table.fixed && rows.first?.last == "┐" && rows.last?.last == "┘")
                }
                let arithmetic = tables.first { $0.text.contains("│ float ") }!
                let bytes = Array(arithmetic.text.utf8)
                let labels = arithmetic.links.map { String(decoding: bytes[$0.range], as: UTF8.self) }
                precondition(labels.contains("5.10") && labels.contains("3.3.22"))
                let pages = blocks.map(\.text)
                let rows = pages.joined(separator: "\n").split(separator: "\n")
                let loop = rows.firstIndex { $0.contains("─repeatable_parameter─┴") }!
                let corner = rows[loop-2].prefix { $0 != "┌" }.count
                precondition(rows[loop-1].dropFirst(corner).first == "▼")
                precondition(rows.contains { $0.contains("= ? 1/7 + 1/8 + 1/9") })
                let system = rows.firstIndex { $0.contains("─system─(─'─┬─PROLOG") }!
                precondition(rows[system].hasPrefix("   ►►──") && rows[system].hasSuffix("─►"))
                precondition(rows[system+2].hasPrefix("   ►──") && rows[system+2].hasSuffix("─►◄"))
                for (main, branch) in [("IMMCMD─name", "OFF"), ("LOAD─name", "EXECUTE")] {
                    let i = rows.firstIndex { $0.contains(main) && $0.hasSuffix("┤") }!
                    let top = Array(rows[i])
                    let bottom = Array(rows[i+1])
                    precondition(bottom.contains("│") && rows[i+1].contains(branch))
                    precondition(bottom.count == top.count && bottom.last == "│")
                    precondition(top.indices.filter { top[$0] == "┬" } ==
                                 bottom.indices.filter { bottom[$0] == "└" || bottom[$0] == "┘" })
                }
                let example = rows.first { $0.contains("term_get(pragma,trailgained,2048)") && $0.last == "│" }!
                precondition(example.count == 79)
                precondition(links == 7489)
                let dp = book.topics.first { $0.title.hasPrefix("DP--cause a break") }!
                let dpBlocks = try book.blocks(dp)
                precondition(dpBlocks.first?.reflow == true)
                let intro = dpBlocks.first { $0.text.contains("In the following VM") }!
                precondition(!intro.fixed && intro.reflow)
                let styles = intro.fonts.map {
                    String($0.code) + "=" + String(decoding: Array(intro.text.utf8)[$0.range], as: UTF8.self)
                }
                precondition(intro.fonts.map(\.traits) == [INF_BOLD, INF_MONO, INF_MONO])
                precondition(styles == ["2=VM", "E=DP", "X=loop"])
                precondition(dpBlocks.contains { $0.fixed && $0.text.contains("loop()") })
                precondition(dpBlocks.contains { $0.fixed && $0.text.contains("──DP─") })
                precondition(dpBlocks.contains { !$0.fixed && $0.fonts.first?.code == "K" && $0.text.contains("Syntax") })
                let dpRows = dpBlocks.flatMap { $0.text.split(separator: "\n") }
                let frame = dpRows.first { $0.contains("┌─") }!
                let traces = dpRows.filter { $0.contains("loop()") }
                precondition(traces.count == 2)
                for trace in traces {
                    precondition(trace.hasPrefix("   │ 1     -->   loop()"))
                    precondition(trace.last == "│" && trace.count == frame.count)
                }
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
