import PDFKit

@main struct CheckPDF {
    @MainActor static func main() async throws {
        for path in CommandLine.arguments.dropFirst() {
            let url = URL(fileURLWithPath: path)
            let book = try Book(url: url)
            guard let doc = PDFDocument(url: url) else { throw Book.Failure.malformed }
            precondition(book.isPDF && doc.pageCount == book.topics.count)
            if doc.pageCount == 2 {
                precondition(doc.pageLabels()[1] == "Next chapter")
                let link = doc.page(at: 0)!.annotations.first!
                let target = link.destination?.page ?? (link.action as? PDFActionGoTo)?.destination.page
                precondition(target === doc.page(at: 1))
            } else {
                precondition(doc.pageCount == 341)
                let hits = try await book.search("Displaying Text and Graphics")
                precondition(hits.contains { $0.index == 4 } && hits.contains { $0.index == 47 })
                let bytes = try book.topics.reduce(0) { try $0 + book.text($1).utf8.count }
                precondition(bytes > 400000)
                print("Searchable PDF text:", bytes, "bytes")
            }
            for index in [0, doc.pageCount / 2, doc.pageCount-1] {
                let page = doc.page(at: index)!
                let thumbnail = page.thumbnail(of: NSSize(width: 256, height: 320), for: .cropBox)
                precondition(thumbnail.tiffRepresentation != nil)
            }
            print("Checked", doc.pageCount, "PDF pages in", url.lastPathComponent)
        }
    }
}
