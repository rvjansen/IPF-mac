import Foundation

struct Book {
    struct Topic {
        let title: String
        let level: Int
        let cells: [Int]
    }

    let title: String
    let topics: [Topic]
    private let bytes: Bytes
    private let words: [String]
    private let cellTable: Int
    private let cellCount: Int

    enum Failure: LocalizedError {
        case malformed, encoding(Int), tooLarge
        var errorDescription: String? {
            switch self {
            case .malformed: return "This file is incomplete or isn't an OS/2 INF book."
            case .encoding(let n): return "Code page \(n) is unavailable on this Mac."
            case .tooLarge: return "This book or topic exceeds the viewer's size limit."
            }
        }
    }

    // The packed OS/2 records are little-endian and frequently unaligned.
    private struct Bytes {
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

    init(url: URL) throws {
        let b = Bytes(data: try Data(contentsOf: url, options: .mappedIfSafe))
        guard b.data.count >= 155, b.data.prefix(3) == Data("HSP".utf8),
              try b.word(8) > 0 else { throw Failure.malformed }
        bytes = b
        let nls = try b.offset(83)
        let page = try nls == 0 ? 850 : b.word(nls + 8)
        var encoding = String.Encoding.utf8
        if page != 0 && page != 65001 {
            let code = CFStringConvertWindowsCodepageToEncoding(UInt32(page))
            guard code != kCFStringEncodingInvalidId else { throw Failure.encoding(page) }
            encoding = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(code))
        }
        func decode(_ start: Int, _ end: Int) throws -> String {
            guard start <= end, end <= b.data.count else { throw Failure.malformed }
            let raw = b.data[start..<end].prefix { $0 != 0 }
            return String(data: raw, encoding: encoding) ?? String(decoding: raw, as: UTF8.self)
        }
        let name = try decode(107, 155)
        title = name.isEmpty ? url.lastPathComponent : name
        cellCount = try b.word(62)
        cellTable = try b.offset(64)
        var dictionary = [String]()
        var p = try b.offset(74)
        for _ in 0..<(try b.word(72)) {
            let length = try b.byte(p)
            dictionary.append(try decode(p + 1, p + length))
            p += length
        }
        words = dictionary

        let table = try b.offset(18)
        var list = [Topic]()
        for i in 0..<(try b.word(8)) {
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
                              level: flags & 15, cells: cells))
        }
        topics = list
    }

    struct Block {
        let text: String
        let fixed: Bool
    }

    func text(_ topic: Topic) throws -> String {
        try blocks(topic).map(\.text).joined(separator: "\n")
    }

    func blocks(_ topic: Topic) throws -> [Block] {
        var blocks = [Block]()
        var fixed = false
        var result = ""
        var spacing = true
        var pendingSpace = false
        func flush() {
            let text = result.trimmingCharacters(in: .newlines)
            if !text.isEmpty { blocks.append(Block(text: text, fixed: fixed)) }
            result = ""
            pendingSpace = false
        }
        var budget = 8_000_000
        for index in topic.cells {
            guard index < cellCount else { throw Failure.malformed }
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
                    switch try bytes.byte(p+1) {
                    case 11, 12:
                        flush()
                        fixed = try bytes.byte(p+1) == 11
                    case 14:
                        result += "\n[Image]\n"
                        pendingSpace = false
                    default: break
                    }
                    p += size
                default:
                    guard token < count else { throw Failure.malformed }
                    let id = try bytes.word(local + token * 2)
                    guard words.indices.contains(id) else { throw Failure.malformed }
                    if pendingSpace { result += " " }
                    result += words[id]
                    budget -= words[id].utf8.count
                    // Tables and examples encode their own spaces in dictionary words.
                    pendingSpace = spacing && !fixed
                }
            }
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
