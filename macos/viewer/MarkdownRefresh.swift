import Foundation

// Check the path, not an open descriptor. Editors can rename the original
// to a backup and create a new file, even on consecutive saves.
struct MarkdownRevision: Equatable {
    let inode: ino_t
    let size: off_t
    let seconds: Int
    let nanoseconds: Int

    init?(_ url: URL) {
        var info = stat()
        guard stat(url.path, &info) == 0 else { return nil }
        inode = info.st_ino
        size = info.st_size
        seconds = info.st_mtimespec.tv_sec
        nanoseconds = info.st_mtimespec.tv_nsec
    }

    static func next(at url: URL, after initial: Self?) async throws -> (Book, MarkdownDocument, Self) {
        var previous = initial
        while true {
            try await Task.sleep(for: .milliseconds(600))
            guard let revision = Self(url), revision != previous, revision.size > 0 else { continue }
            // Let truncate/write sequences settle before starting the parser.
            try await Task.sleep(for: .milliseconds(150))
            guard Self(url) == revision else { continue }
            previous = revision
            guard let book = try? Book(url: url), book.isMarkdown,
                  let document = try? MarkdownDocument(book: book, url: url),
                  !document.sections.isEmpty, Self(url) == revision else { continue }
            return (book, document, revision)
        }
    }
}

extension MarkdownDocument {
    // Match duplicate headings using the same suffixes as Markdown links.
    func remap(to updated: MarkdownDocument) -> [Int: Int] {
        var indices = [Int: Int]()
        for (anchor, index) in anchors {
            indices[index] = updated.anchors[anchor]
        }
        return indices
    }
}
