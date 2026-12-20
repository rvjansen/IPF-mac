import Foundation

// Swift owns the lifetime of the shared engine and copies just the requested
// UTF-8 page into value types suitable for SwiftUI.
final class Book {
    let handle: OpaquePointer
    let topics: [Topic]
    let title: String
    var isPDF: Bool { inf_is_pdf(handle) != 0 }
    var isBookManager: Bool { inf_is_boo(handle) != 0 }
    var codePage: Int { Int(inf_code_page(handle)) }

    struct Topic {
        let index: Int
        let title: String
        let hidden: Bool
        let level: Int
    }

    enum Failure: LocalizedError {
        case malformed, tooLarge, export, unsupportedPDF
        var errorDescription: String? {
            switch self {
            case .unsupportedPDF: return "This PDF could not be opened. The experimental reader supports unencrypted PDFs with classic cross-reference tables."
            case .malformed: return "This file is incomplete or uses an unsupported book format."
            case .tooLarge: return "This book or topic exceeds the viewer's size limit."
            case .export: return "Could not create the project. Choose a new folder in a writable location."
            }
        }
    }

    init(url: URL) throws {
        var status: Int32 = 0
        guard let book = inf_open(url.path, &status) else {
            if status == INF_LIMIT { throw Failure.tooLarge }
            throw url.pathExtension.lowercased() == "pdf" ? Failure.unsupportedPDF : Failure.malformed
        }
        handle = book
        let label = String(cString: inf_title(book))
        title = label.isEmpty ? url.deletingPathExtension().lastPathComponent : label
        topics = (0..<inf_topic_count(book)).map { i in
            let page = inf_get_page(book, i)!.pointee
            return Topic(index: i, title: String(cString: page.title), hidden: page.hidden != 0, level: Int(page.level))
        }
    }

    deinit { inf_close(handle) }

    struct Link {
        let target: Int
        let range: Range<Int>  // UTF-8 byte offsets within the block
    }

    struct FontSpan {
        let code: Character
        let traits: Int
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
        try Task.checkCancellation()
        guard let result = inf_search(handle, query) else { throw Failure.tooLarge }
        defer { free(result) }
        try Task.checkCancellation()
        return String(cString: result).split(separator: "\n").compactMap { line in
            guard let sep = line.firstIndex(of: " "), let index = Int(line[..<sep]) else { return nil }
            return Hit(index: index, excerpt: String(line[line.index(after: sep)...]))
        }
    }

    func text(_ topic: Topic) throws -> String {
        guard let page = inf_get_page(handle, topic.index) else { throw Failure.malformed }
        return String(cString: page.pointee.text)
    }

    func blocks(_ topic: Topic, onAutoLink: (Int) -> Void = { _ in }) throws -> [Block] {
        guard let page = inf_get_page(handle, topic.index)?.pointee else { throw Failure.malformed }
        for target in UnsafeBufferPointer(start: page.automatic, count: page.auto_count) {
            onAutoLink(Int(target))
        }
        return UnsafeBufferPointer(start: page.blocks, count: page.block_count).map { part in
            var links = [Link]()
            var fonts = [FontSpan]()
            for span in UnsafeBufferPointer(start: part.spans, count: part.span_count) {
                let range = span.start..<(span.start + span.length)
                if span.code == 0 {
                    links.append(Link(target: Int(span.target), range: range))
                } else if let code = UnicodeScalar(Int(span.code)) {
                    fonts.append(FontSpan(code: Character(code), traits: Int(span.traits), range: range))
                }
            }
            return Block(text: String(cString: part.text), fixed: part.fixed != 0, links: links,
                         image: part.image < 0 ? nil : Int(part.image), fonts: fonts, reflow: part.reflow != 0)
        }
    }

    func recover(to folder: URL) throws {
        switch inf_recover(handle, folder.path) {
        case Int32(INF_OK): return
        case Int32(INF_LIMIT): throw Failure.tooLarge
        case Int32(INF_IO): throw Failure.export
        default: throw Failure.malformed
        }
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
