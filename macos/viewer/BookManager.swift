import Foundation

// The cREXX reader resolves all binary offsets, dictionary references and
// topic boundaries. Keep BookManager presentation controls local to this adapter.
struct BookManager {
    let title: String
    var topics = [Book.Topic]()
    var pages = [[Book.Block]]()

    init(_ url: URL) throws {
        var status: Int32 = 0
        guard let buffer = boo_read(url.path, &status) else {
            throw status == INF_LIMIT ? Book.Failure.tooLarge : Book.Failure.malformed
        }
        defer { free(buffer) }
        let stream = String(cString: buffer)
        var sections = [[Substring]]()
        var heading: String?
        for record in stream.split(separator: "\n") {
            if record == "#" {
                sections.append([])
            } else if record.first == ">" {
                let line = record.dropFirst()
                if !sections.isEmpty {
                    sections[sections.count-1].append(line)
                } else if line.hasPrefix("ctitle=") {
                    heading = String(line.dropFirst(7))
                }
            } else { throw Book.Failure.malformed }
        }
        guard !sections.isEmpty else { throw Book.Failure.malformed }
        title = heading ?? url.deletingPathExtension().lastPathComponent

        // Collect destinations before resolving forward references.
        var targets = [String: Int]()
        for (index, lines) in sections.enumerated() {
            guard let first = lines.first, first.hasPrefix("sh") else { throw Book.Failure.malformed }
            let name = first.dropFirst(2).uppercased()
            targets[name] = index
            var level = 1
            var label = name
            for line in lines {
                if line.hasPrefix("cparent "), let parent = targets[line.dropFirst(8).uppercased()], parent < index {
                    level = topics[parent].level + 1
                } else if line.hasPrefix("ST") {
                    let text = line.drop(while: { $0 != " " }).trimmingCharacters(in: .whitespaces)
                    if !text.isEmpty { label = text }
                } else if line.hasPrefix("SR") {
                    let key = line.dropFirst(2).uppercased()
                    targets[key] = index
                }
            }
            topics.append(Book.Topic(title: label, hidden: false, level: level, cells: [index]))
        }
        pages = sections.map { Self.render($0, targets) }
    }

    private static func render(_ lines: [Substring], _ targets: [String: Int]) -> [Book.Block] {
        var blocks = [Book.Block]()
        var text = ""
        var links = [Book.Link]()
        var selections = [(Int, Int, Int)]()

        func flush() {
            guard !text.isEmpty else { return }
            blocks.append(Book.Block(text: text, fixed: true, links: links, image: nil))
            text = ""
            links.removeAll()
        }
        for line in lines {
            var row: String
            var destination: Int?
            if line.isEmpty {
                flush()
                continue
            } else if line.first == " " {
                row = String(line)
            } else if line.hasPrefix("cselect ") {
                let parts = line.split(separator: " ")
                if parts.count >= 4, let start = Int(parts[1]), let length = Int(parts[2]),
                   start >= 0, length > 0, let target = targets[parts[3].uppercased()] {
                    selections.append((start, length, target))
                }
                continue
            } else if line.hasPrefix("ctoce ") || line.hasPrefix("cmitem ") {
                let pos = line.hasPrefix("ctoce ") ? 3 : 1
                let parts = line.split(separator: " ", maxSplits: pos+1)
                guard parts.count > pos+1 else { continue }
                destination = targets[parts[pos].uppercased()]
                let indent = pos == 3 ? Int(parts[1]) ?? 0 : 0
                row = String(repeating: "  ", count: min(12, max(0, indent))) + parts[pos+1]
            } else if line.hasPrefix("citerm ") {
                let parts = line.split(separator: "\t", omittingEmptySubsequences: false)
                guard parts.count >= 4 else { continue }
                destination = targets[parts[3].uppercased()]
                row = (parts[2] == "1" ? "" : "  ") + parts[1]
            } else { continue }

            if text.utf8.count > 4096 { flush() }
            if !text.isEmpty { text += "\n" }
            let base = text.utf8.count
            if let target = destination {
                links.append(Book.Link(target: target, range: base..<(base+row.utf8.count)))
            }
            for (start, length, target) in selections {
                let prefix = row.prefix(start)
                let end = base + prefix.utf8.count
                let width = row.dropFirst(start).prefix(length).utf8.count
                if width > 0 { links.append(Book.Link(target: target, range: end..<(end+width))) }
            }
            selections.removeAll()
            text += row
        }
        flush()
        return blocks
    }
}
