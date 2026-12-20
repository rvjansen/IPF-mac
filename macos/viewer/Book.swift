import Foundation

struct Book {
    struct Topic {
        let title: String
        let hidden: Bool
        let level: Int
        let cells: [Int]
    }

    var isBookManager: Bool {
        #if CREXX_VIEWER
        return booPages != nil
        #else
        return false
        #endif
    }

    let title: String
    let topics: [Topic]
    let codePage: Int
    let sourceEncoding: String.Encoding
    let bytes: Bytes
    let words: [String]
    private let cellTable: Int
    private let cellCount: Int

    enum Failure: LocalizedError {
        case malformed, encoding(Int), tooLarge
        var errorDescription: String? {
            switch self {
            case .malformed: return "This file is incomplete or uses an unsupported book format."
            case .encoding(let n): return "Code page \(n) is unavailable on this Mac."
            case .tooLarge: return "This book or topic exceeds the viewer's size limit."
            }
        }
    }

    // The packed OS/2 records are little-endian and frequently unaligned.
    struct Bytes {
        let data: Data
        func byte(_ p: Int) throws -> Int {
            guard data.indices.contains(p) else { throw Failure.malformed }
            return Int(data[p])
        }
        func word(_ p: Int) throws -> Int {
            try byte(p) | (byte(p+1) << 8)
        }
        func offset(_ p: Int) throws -> Int {
            try word(p) | (word(p+2) << 16)
        }
    }

    #if CREXX_VIEWER
    private let booPages: [[Block]]?
    let fields: [Int]
    private let decodedCells: [[Event]]
    #endif

    init(url: URL) throws {
        let b = Bytes(data: try Data(contentsOf: url, options: .mappedIfSafe))
        bytes = b
        guard b.data.count >= 155 else { throw Failure.malformed }
        #if CREXX_VIEWER
        if url.pathExtension.lowercased() == "boo" {
            guard b.data.count <= 256 * 1024 * 1024 else { throw Failure.tooLarge }
            let book = try BookManager(url)
            title = book.title
            topics = book.topics
            booPages = book.pages
            codePage = 500
            sourceEncoding = .utf8
            words = []
            fields = []
            decodedCells = []
            cellTable = 0
            cellCount = 0
            return
        }
        booPages = nil
        let records = try Records(url)
        let fields = try (0..<7).map { _ in try records.next() }
        self.fields = fields
        guard (1...65535).contains(fields[0]), fields[2] <= 65535, fields[4] <= 65535
        else { throw Failure.malformed }
        let topicCount = records.topicCount
        cellCount = fields[2]
        cellTable = fields[3]
        let wordCount = fields[4], nls = fields[6]
        #else
        let topicCount = try b.word(8), table = try b.offset(18)
        guard b.data.prefix(3) == Data("HSP".utf8), topicCount > 0 else { throw Failure.malformed }
        cellCount = try b.word(62)
        cellTable = try b.offset(64)
        let wordCount = try b.word(72), dictionaryOffset = try b.offset(74), nls = try b.offset(83)
        #endif
        let page = try nls == 0 ? 850 : b.word(nls + 8)
        var encoding = String.Encoding.utf8
        if page != 0 && page != 65001 {
            let code = CFStringConvertWindowsCodepageToEncoding(UInt32(page))
            guard code != kCFStringEncodingInvalidId else { throw Failure.encoding(page) }
            encoding = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(code))
        }
        codePage = page
        sourceEncoding = encoding
        func decode(_ start: Int, _ end: Int) throws -> String {
            guard start <= end, end <= b.data.count else { throw Failure.malformed }
            let raw = b.data[start..<end].prefix { $0 != 0 }
            return String(data: raw, encoding: encoding) ?? String(decoding: raw, as: UTF8.self)
        }
        let name = try decode(107, 155)
        title = name.isEmpty ? url.lastPathComponent : name
        var dictionary = [String]()
        #if CREXX_VIEWER
        for _ in 0..<wordCount {
            let start = try records.next()
            dictionary.append(try decode(start, records.next()))
        }
        words = dictionary
        var list = [Topic]()
        for i in 0..<topicCount {
            let start = try records.next()
            let heading = try decode(start, records.next())
            let hidden = try records.next(0...1) == 1
            let level = try records.next(0...15)
            let count = try records.next(0...255)
            let cells = try (0..<count).map { _ in try records.next() }
            list.append(Topic(title: heading.isEmpty ? "Topic \(i+1)" : heading,
                              hidden: hidden, level: level, cells: cells))
        }
        decodedCells = try (0..<cellCount).map { _ in
            try Self.readCell(records, words: wordCount, topics: topicCount)
        }
        try records.finish()
        #else
        var p = dictionaryOffset
        for _ in 0..<wordCount {
            let length = try b.byte(p)
            dictionary.append(try decode(p + 1, p + length))
            p += length
        }
        words = dictionary

        var list = [Topic]()
        for i in 0..<topicCount {
            let start = try b.offset(table + i * 4)
            let end = try start + b.byte(start)
            let flags = try b.byte(start + 1)
            let count = try b.byte(start + 2)
            var cursor = start + 3
            if flags & 32 != 0 {
                let ext = try b.word(cursor)
                cursor += 2
                // Optional origin, size, style, group and controls.
                for (mask, size) in [(1,5),(2,5),(8,2),(1024,2),(64,2)] where ext & mask != 0 {
                    cursor += size
                }
            }
            let heading = try decode(cursor + count * 2, end)
            let cells = try (0..<count).map { try b.word(cursor + $0 * 2) }
            list.append(Topic(title: heading.isEmpty ? "Topic \(i+1)" : heading,
                              hidden: flags & 64 != 0, level: flags & 15, cells: cells))
        }
        #endif
        topics = list
    }

    struct Link {
        let target: Int
        let range: Range<Int>  // UTF-8 byte offsets within the block
    }

    struct FontSpan {
        let code: Character
        let range: Range<Int>  // UTF-8 byte offsets, like Link
    }

    struct Block {
        let text: String
        let fixed: Bool
        let links: [Link]
        let image: Int?
        var fonts = [FontSpan]()
        var reflow = false
    }

    struct Hit {
        let index: Int
        let excerpt: String
    }

    func search(_ query: String) async throws -> [Hit] {
        var hits = [Hit]()
        for (i, topic) in topics.enumerated() {
            try Task.checkCancellation()
            let body = (try? text(topic)) ?? ""
            if let match = body.localizedStandardRange(of: query) {
                let start = body.index(match.lowerBound, offsetBy: -30, limitedBy: body.startIndex) ?? body.startIndex
                let excerpt = body[start...].prefix(105).replacingOccurrences(of: "\n", with: " ")
                hits.append(Hit(index: i, excerpt: (start == body.startIndex ? "" : "…") + excerpt))
            } else if topic.title.localizedStandardContains(query) {
                hits.append(Hit(index: i, excerpt: ""))
            }
        }
        return hits
    }

    func text(_ topic: Topic) throws -> String {
        try blocks(topic).map(\.text).joined(separator: "\n")
    }

    func blocks(_ topic: Topic, onAutoLink: (Int) -> Void = { _ in }) throws -> [Block] {
        #if CREXX_VIEWER
        if let pages = booPages {
            guard let index = topic.cells.first, pages.indices.contains(index) else { throw Failure.malformed }
            return pages[index]
        }
        #endif
        var blocks = [Block]()
        var fixed = false
        var result = ""
        var spacing = true
        var pendingSpace = false
        var links = [Link]()
        var target: Int?
        var linkStart = 0
        func closeLink() {
            if let target, linkStart < result.utf8.count {
                links.append(Link(target: target, range: linkStart..<result.utf8.count))
            }
            target = nil
        }
        func flush() {
            let continuation = target
            closeLink()
            let prefix = result.utf8.prefix { $0 == 10 }.count
            let text = result.trimmingCharacters(in: .newlines)
            if !text.isEmpty {
                let adjusted = links.compactMap { link -> Link? in
                    let low = max(0, link.range.lowerBound - prefix)
                    let high = min(text.utf8.count, link.range.upperBound - prefix)
                    return low < high ? Link(target: link.target, range: low..<high) : nil
                }
                blocks.append(Block(text: text, fixed: fixed, links: adjusted, image: nil))
            }
            links.removeAll()
            target = continuation
            linkStart = 0
            result = ""
            pendingSpace = false
        }
        var budget = 8_000_000
        func appendWord(_ id: Int) {
            if pendingSpace {
                if target != nil && linkStart == result.utf8.count { linkStart += 1 }
                result += " "
            }
            result += words[id]
            budget -= words[id].utf8.count
            // Tables and examples encode their own spaces in dictionary words.
            pendingSpace = spacing && !fixed
        }
        for index in topic.cells {
            // Each cell has its own dictionary and starts with automatic spacing.
            spacing = true
            guard index < cellCount else { throw Failure.malformed }
            #if CREXX_VIEWER
            for event in decodedCells[index] {
                budget -= 1
                guard budget > 0 else { throw Failure.tooLarge }
                switch event {
                case .word(let id): appendWord(id)
                case .paragraph, .newline:
                    spacing = true
                    if case .paragraph = event { result += "\n" }
                    result += "\n"
                    pendingSpace = false
                case .toggle: if !fixed { spacing.toggle() }
                case .space:
                    result += pendingSpace ? "  " : " "
                    pendingSpace = false
                case .close: closeLink()
                case .link(let destination):
                    target = destination
                    linkStart = result.utf8.count
                case .auto(let destination): onAutoLink(destination)
                case .fixed(let value):
                    flush()
                    fixed = value
                case .image(let offset):
                    flush()
                    blocks.append(Block(text: "", fixed: false, links: [], image: offset))
                }
            }
            #else
            let cell = try bytes.offset(cellTable + index * 4)
            let local = try bytes.offset(cell + 1)
            let count = try bytes.byte(cell + 5)
            var p = cell + 8
            let end = try p + bytes.word(cell + 6)
            guard end <= bytes.data.count else { throw Failure.malformed }
            while p < end {
                let token = try bytes.byte(p)
                p += 1
                budget -= 1
                guard budget > 0 else { throw Failure.tooLarge }
                switch token {
                case 250, 253:
                    spacing = true
                    result += token == 250 ? "\n\n" : "\n"
                    pendingSpace = false
                case 251: break
                case 252: if !fixed { spacing.toggle() }
                case 254:
                    result += pendingSpace ? "  " : " "
                    pendingSpace = false
                case 255:
                    let size = try bytes.byte(p)
                    guard size >= 2, p + size <= end else { throw Failure.malformed }
                    let kind = try bytes.byte(p+1)
                    switch kind {
                    case 5, 7:
                        closeLink()
                        if size >= 4 {
                            let destination = try bytes.word(p+2)
                            if topics.indices.contains(destination) {
                                // Automatic panel links have no clickable label or end tag.
                                if kind == 5, size >= 5, try bytes.byte(p+4) & 0x40 != 0 {
                                    onAutoLink(destination)
                                    break
                                }
                                target = destination
                                linkStart = result.utf8.count
                            }
                        }
                    case 8, 24: closeLink()
                    case 11, 12:
                        flush()
                        fixed = try bytes.byte(p+1) == 11
                    case 14, 15:
                        if kind == 15 {
                            guard size >= 8, try bytes.byte(p+2) == 0 else { break }
                        }
                        guard size >= 7 else { throw Failure.malformed }
                        let offset = try bytes.offset(p + (kind == 14 ? 3 : 4))
                        flush()
                        blocks.append(Block(text: "", fixed: false, links: [], image: offset))
                    default: break
                    }
                    p += size
                default:
                    guard token < count else { throw Failure.malformed }
                    let id = try bytes.word(local + token * 2)
                    guard words.indices.contains(id) else { throw Failure.malformed }
                    appendWord(id)
                }
            }
            #endif
        }
        flush()
        return blocks
    }
}

// Topic numbers remain stable when branches are hidden or filtered.
struct Chapters {
    let ancestors: [[Int]]
    let branches: Set<Int>

    init(levels: [Int] = []) {
        var path = [Int]()
        var parents = [[Int]]()
        var branches = Set<Int>()
        for i in levels.indices {
            while let last = path.last, levels[last] >= levels[i] { path.removeLast() }
            if let parent = path.last { branches.insert(parent) }
            parents.append(path)
            path.append(i)
        }
        self.ancestors = parents
        self.branches = branches
    }

    func visible(collapsed: Set<Int>) -> [Int] {
        ancestors.indices.filter { collapsed.isDisjoint(with: ancestors[$0]) }
    }
}
