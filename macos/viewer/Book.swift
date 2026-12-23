import Foundation
import PDFKit

// Swift owns the lifetime of the shared engine and copies just the requested
// UTF-8 page into value types suitable for SwiftUI.
final class Book {
    let handle: OpaquePointer?
    // Topic views and sidebar thumbnails share artwork within this book.
    let bitmapCache: NSCache<NSNumber, CGImage> = {
        let cache = NSCache<NSNumber, CGImage>()
        cache.totalCostLimit = 32 << 20
        return cache
    }()
    private(set) var nativePDF: PDFDocument?
    let topics: [Topic]
    let title: String
    var isMarkdown: Bool { handle.map { inf_is_markdown($0) != 0 } ?? false }
    var isDjVu: Bool { handle.map { inf_is_djvu($0) != 0 } ?? false }
    var contents: [Topic] {
        guard let handle, isDjVu else { return topics }
        var count = 0
        guard let entries = inf_bookmarks(handle, &count) else { return topics }
        return UnsafeBufferPointer(start: entries, count: count).map {
            Topic(index: $0.index, title: "\($0.index+1) · \(String(cString: $0.title))",
                  hidden: false, level: Int($0.level))
        }
    }
    var isPDF: Bool { nativePDF != nil || handle.map { inf_is_pdf($0) != 0 } == true }
    var isBookManager: Bool { handle.map { inf_is_boo($0) != 0 } ?? false }
    var codePage: Int { handle.map { Int(inf_code_page($0)) } ?? 0 }

    struct Topic {
        let index: Int
        let title: String
        let hidden: Bool
        let level: Int
    }

    enum Failure: LocalizedError {
        case malformed, tooLarge, export, unsupportedPDF, markdown
        var errorDescription: String? {
            switch self {
            case .markdown: return "Could not export Markdown. Scanned documents need a searchable OCR text layer."
            case .unsupportedPDF: return "This PDF could not be opened. Check whether it is damaged or requires a password."
            case .malformed: return "This file is incomplete or uses an unsupported book format."
            case .tooLarge: return "This book or topic exceeds the viewer's size limit."
            case .export: return "Could not create the project. Choose a new folder in a writable location."
            }
        }
    }

    init(url: URL) throws {
        var status: Int32 = 0
        guard let book = inf_open(url.path, &status) else {
            guard url.pathExtension.lowercased() == "pdf" else {
                throw status == INF_LIMIT ? Failure.tooLarge : Failure.malformed
            }
            // PDFKit can also open PDFs beyond the portable reader's 1 GiB limit.
            guard let pdf = PDFDocument(url: url), !pdf.isLocked, pdf.pageCount > 0 else {
                throw Failure.unsupportedPDF
            }
            guard pdf.pageCount <= 65535 else { throw Failure.tooLarge }
            handle = nil
            nativePDF = pdf
            title = url.deletingPathExtension().lastPathComponent
            topics = (0..<pdf.pageCount).map {
                Topic(index: $0, title: "Page \($0 + 1)", hidden: false, level: 1)
            }
            return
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
        let imageFit: Bool
        let markdownStyle: String?
        var fonts = [FontSpan]()
        var reflow = false
    }

    struct Hit {
        let index: Int
        let excerpt: String
    }

    func search(_ query: String) async throws -> [Hit] {
        try Task.checkCancellation()
        guard let handle else { return try await searchNativePDF(query) }
        guard let result = inf_search(handle, query) else { throw Failure.tooLarge }
        defer { free(result) }
        try Task.checkCancellation()
        return String(cString: result).split(separator: "\n").compactMap { line in
            guard let sep = line.firstIndex(of: " "), let index = Int(line[..<sep]) else { return nil }
            return Hit(index: index, excerpt: String(line[line.index(after: sep)...]))
        }
    }

    // Share PDFKit pages with the view on the main actor. Yield between
    // batches so edits to the search field can cancel an in-progress scan.
    @MainActor private func searchNativePDF(_ query: String) async throws -> [Hit] {
        var hits = [Hit]()
        for topic in topics {
            if topic.index % 8 == 0 { await Task.yield() }
            try Task.checkCancellation()
            let text = try text(topic)
            if let match = text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) {
                let excerpt = text[..<match.lowerBound].suffix(35) + text[match.lowerBound...].prefix(85)
                hits.append(Hit(index: topic.index, excerpt: String(excerpt).replacingOccurrences(of: "\n", with: " ")))
            }
        }
        return hits
    }

    func text(_ topic: Topic) throws -> String {
        if let pdf = nativePDF {
            guard let page = pdf.page(at: topic.index) else { throw Failure.malformed }
            return page.string ?? ""
        }
        guard let handle, let page = inf_get_page(handle, topic.index) else { throw Failure.malformed }
        return String(cString: page.pointee.text)
    }

    func blocks(_ topic: Topic, onAutoLink: (Int) -> Void = { _ in }) throws -> [Block] {
        guard let handle, let page = inf_get_page(handle, topic.index)?.pointee else { throw Failure.malformed }
        for target in UnsafeBufferPointer(start: page.automatic, count: page.auto_count) {
            onAutoLink(Int(target))
        }
        return UnsafeBufferPointer(start: page.blocks, count: page.block_count).enumerated().map { index, part in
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
                         image: part.image < 0 ? nil : Int(part.image),
                         imageFit: part.image >= 0 && part.image_fit != 0,
                         markdownStyle: page.markdown_styles?[index].map { String(cString: $0) },
                         fonts: fonts, reflow: part.image < 0 && part.reflow != 0)
        }
    }

    @MainActor func markdown() async throws -> Data {
        if let pdf = nativePDF {
            var pages = [UnsafePointer<CChar>?]()
            defer { for page in pages { free(UnsafeMutablePointer(mutating: page)) } }
            var bytes = 0
            for i in 0..<pdf.pageCount {
                if i % 8 == 0 { await Task.yield() }
                let text = pdf.page(at: i)?.string ?? ""
                bytes += text.utf8.count
                guard bytes <= 64 * 1024 * 1024, let copy = strdup(text) else { throw Failure.tooLarge }
                pages.append(UnsafePointer(copy))
            }
            return try Self.markdownData(inf_markdown_pages(pages, pages.count))
        }
        return try await Task.detached(priority: .userInitiated) { [self] in
            guard let handle else { throw Failure.markdown }
            return try withExtendedLifetime(self) { try Self.markdownData(inf_markdown(handle)) }
        }.value
    }

    private static func markdownData(_ buffer: UnsafeMutablePointer<CChar>?) throws -> Data {
        guard let buffer else { throw Failure.markdown }
        return Data(bytesNoCopy: buffer, count: strlen(buffer), deallocator: .free)
    }

    func recover(to folder: URL) throws {
        guard let handle else { throw Failure.export }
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

// Both Apple readers use zero-based page indices, including a possible
// standalone cover and an unpaired final page.
struct PageLayout {
    let count: Int
    let paired: Bool
    let separateCover: Bool

    private var width: Int { paired ? 2 : 1 }
    private var offset: Int { paired && separateCover ? 1 : 0 }

    func spread(_ index: Int) -> Int { (index + offset) / width }
    func start(_ spread: Int) -> Int { max(0, spread * width - offset) }

    func pages(at index: Int) -> Range<Int> {
        let number = spread(index)
        return start(number)..<min(count, start(number + 1))
    }

    func destination(from index: Int, by step: Int) -> Int? {
        let number = spread(index) + step
        guard number >= 0, start(number) < count else { return nil }
        return start(number)
    }
}
