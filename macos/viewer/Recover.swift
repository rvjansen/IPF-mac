import Foundation

extension Book {
    var profile: String {
        switch codePage {
        case 850: return "en_US"
        case 437: return "en_US437"
        case 932: return "ja_JA"
        default: return "enUSUTF8"
        }
    }

    private func resources() throws -> [Int: Int] {
        let count = try bytes.word(22), start = try bytes.offset(24)
        var numbers = [Int: Int]()
        for n in 0..<count {
            let topic = try bytes.word(start + (count + n) * 2)
            let number = try bytes.word(start + n * 2)
            if number > 0 && numbers[topic] == nil { numbers[topic] = number }
        }
        return numbers
    }

    private func indexEntries() throws -> [Int: [String]] {
        var entries = [Int: [String]]()
        for header in [34, 44] {
            var p = try bytes.offset(header+2)
            var parent: Int?
            for i in 0..<(try bytes.word(header)) {
                let end = try p + 5 + bytes.byte(p)
                let flags = try bytes.byte(p+1)
                let topic = try bytes.word(p+3)
                var start = p + 5
                if flags & 128 != 0 { start += try 1 + bytes.byte(start) }
                guard start <= end, end <= bytes.data.count else { throw Failure.malformed }
                let text = String(data: bytes.data[start..<end], encoding: sourceEncoding) ?? ""
                p = try end + 4 * bytes.byte(p+2)
                guard !text.isEmpty, topics.indices.contains(topic), topics[topic].level > 0 else { continue }
                let tag: String
                if header == 44 {
                    tag = ":icmd."
                } else if flags & 2 != 0, let parent {
                    tag = ":i2 refid=I\(parent)."
                } else {
                    parent = i
                    tag = ":i1 id=I\(i)."
                }
                entries[topic, default: []].append(tag + escape(text).replacingOccurrences(of: "\n", with: " "))
            }
        }
        return entries
    }

    // Never let recovered text be interpreted as markup or a line command.
    private func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp.")
            .replacingOccurrences(of: ":", with: "&colon.")
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\n.", with: "\n&per.")
    }

    private func markup(_ block: Block, numbers: [Int: Int]) -> String {
        let raw = Array(block.text.utf8)
        var output = ""
        var cursor = 0
        func part(_ end: Int) -> String {
            let text = String(decoding: raw[cursor..<end], as: UTF8.self)
            cursor = end
            return escape(text)
        }
        for link in block.links {
            output += part(link.range.lowerBound)
            let i = link.target
            let type = topics[i].level == 0 ? "fn" : "hd"
            let destination = numbers[i].map { "res=\($0)" } ?? "refid=T\(i+1)"
            output += ":link reftype=\(type) \(destination)." + part(link.range.upperBound) + ":elink."
        }
        output += part(raw.count)
        if block.fixed {
            if output.hasPrefix(".") { output = "&per." + output.dropFirst() }
            return ":xmp.\n" + output + "\n:exmp.\n"
        }
        return output.components(separatedBy: "\n\n").map {
            ":p." + $0.replacingOccurrences(of: "\n", with: "\n.br\n") + "\n"
        }.joined()
    }

    func recover(to folder: URL) throws {
        guard !isBookManager else { throw Failure.malformed }
        let fm = FileManager.default
        let staging = folder.deletingLastPathComponent().appendingPathComponent(".ipf-" + UUID().uuidString)
        try fm.createDirectory(at: staging, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: staging) }
        let numbers = try resources().filter { topics.indices.contains($0.key) && topics[$0.key].level > 0 }
        let entries = try indexEntries()
        var images = Set<Int>()
        var notes = [String]()
        var source = ":userdoc.\n:title." + escape(title).replacingOccurrences(of: "\n", with: " ") + "\n:docprof toc=123456.\n"
        for (i, topic) in topics.enumerated() {
            let footnote = topic.level == 0
            let heading = escape(topic.title).replacingOccurrences(of: "\n", with: " ")
            if footnote {
                source += "\n:fn id=T\(i+1).\n"
            } else {
                let key = numbers[i].map { "res=\($0)" } ?? "id=T\(i+1)"
                source += "\n:h\(min(6, topic.level)) \(key)\(topic.hidden ? " hide" : "").\(heading)\n"
            }
            for entry in entries[i] ?? [] { source += entry + "\n" }
            var automatic = [Int]()
            let parts = try blocks(topic) { automatic.append($0) }
            for target in automatic {
                let destination = numbers[target].map { "res=\($0)" } ?? "refid=T\(target+1)"
                source += ":link reftype=hd auto \(destination).\n"
            }
            for block in parts {
                if let offset = block.image {
                    let name = "image-\(offset).bmp"
                    if images.insert(offset).inserted {
                        do {
                            let data = try bitmapFile(at: offset)
                            try data.write(to: staging.appendingPathComponent(name))
                        } catch is Failure {
                            notes.append("Unsupported image at offset \(offset)")
                        }
                    }
                    if fm.fileExists(atPath: staging.appendingPathComponent(name).path) {
                        source += ":artwork name='\(name)'.\n"
                    } else { source += ":p.[Image unavailable]\n" }
                } else {
                    source += markup(block, numbers: numbers)
                }
            }
            if footnote { source += ":efn.\n" }
        }
        source += ":euserdoc.\n"
        try source.write(to: staging.appendingPathComponent("book.ipf"), atomically: true, encoding: .utf8)
        let report = """
        UTF-8 IPF reconstruction from code page \(codePage), \(topics.count) topics.
        Run this command in this folder with ipfc for macOS.

        ipfc -i -l \(profile) book.ipf

        Comments, macros, includes and original asset names cannot be recovered.
        Tables use fixed-width text. Presentation and external actions are omitted.
        \(notes.joined(separator: "\n"))
        """
        try report.write(to: staging.appendingPathComponent("README.txt"), atomically: true, encoding: .utf8)
        try fm.moveItem(at: staging, to: folder)
    }
}
