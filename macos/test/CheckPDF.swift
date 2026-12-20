import PDFKit

@main struct CheckPDF {
    @MainActor static func main() async throws {
        for path in CommandLine.arguments.dropFirst() {
            let url = URL(fileURLWithPath: path)
            let book = try Book(url: url)
            guard let doc = GraphicsDocument.open(url, book: book) else { throw Book.Failure.malformed }
            precondition(book.isPDF && doc.pageCount == book.topics.count)
            let markdown = String(decoding: try await book.markdown(), as: UTF8.self)
            precondition(markdown.contains("# Page "))
            guard let handle = book.handle else {
                precondition(markdown.localizedCaseInsensitiveContains("language reference"))
                precondition(doc === book.nativePDF)
                let rows = doc.contentsRows()
                if url.lastPathComponent == "crexx_language_reference.pdf" {
                    let chapters = Chapters(levels: rows.map(\.level))
                    precondition(rows.count == 335 && Set(rows.map(\.index)).count == 207)
                    precondition(rows.first?.index == 12 && !chapters.branches.isEmpty)
                    precondition(chapters.visible(collapsed: chapters.branches).count == rows.filter { $0.level == 1 }.count)
                }
                let hits = try await book.search("language reference")
                precondition(!hits.isEmpty)
                if url.lastPathComponent == "xref.pdf" {
                    precondition(hits.map(\.index) == [1] && doc.contentsRows().first?.title == "2 · Next chapter")
                }
                for i in [0, doc.pageCount / 2, doc.pageCount - 1] {
                    let page = doc.page(at: i)!
                    precondition(page.thumbnail(of: NSSize(width: 256, height: 320), for: .cropBox).tiffRepresentation != nil)
                }
                print("Verified native PDF fallback", doc.pageCount, "pages,", hits.count, "search hits", url.lastPathComponent)
                continue
            }
            if doc.pageCount == 2 {
                precondition(doc.contentsRows().first?.title == "2 · Next chapter")
                let link = doc.page(at: 0)!.annotations.first!
                let target = link.destination?.page ?? (link.action as? PDFActionGoTo)?.destination.page
                precondition(target === doc.page(at: 1))
            } else {
                precondition(doc.pageCount == 341)
                let hits = try await book.search("Displaying Text and Graphics")
                precondition(hits.contains { $0.index == 4 } && hits.contains { $0.index == 47 })
                let bytes = try book.topics.reduce(0) { try $0 + book.text($1).utf8.count }
                precondition(bytes > 400000 && markdown.utf8.count > 400000)
                print("Searchable PDF text:", bytes, "bytes")
            }
            let graphics = book.topics.indices.filter { inf_get_page(handle, $0)?.pointee.drawing != nil }
            if doc.pageCount == 341 { precondition(graphics.count == 341, String(describing: book.topics.indices.filter { !graphics.contains($0) })) }
            for index in Set([0, doc.pageCount / 2, doc.pageCount-1]) {
                let expected = doc.pageCount == 341 || (index == 1 && url.lastPathComponent == "vector.pdf")
                let custom = doc.page(at: index) as! GraphicsPage
                let pixels = 300 * 400 * 4
                func bitmap() -> CGContext {
                    let ctx = CGContext(data: nil, width: 300, height: 400, bitsPerComponent: 8,
                                        bytesPerRow: 1200, space: CGColorSpaceCreateDeviceRGB(),
                                        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
                    ctx.setFillColor(gray: 1, alpha: 1)
                    ctx.fill(CGRect(x: 0, y: 0, width: 300, height: 400))
                    let bounds = custom.bounds(for: .cropBox)
                    ctx.scaleBy(x: 300 / bounds.width, y: 400 / bounds.height)
                    return ctx
                }
                let actual = bitmap(), reference = bitmap()
                let rendered = custom.render(.cropBox, actual)
                precondition(rendered == expected)
                if rendered {
                    reference.drawPDFPage(custom.pageRef!)
                    let a = actual.data!.assumingMemoryBound(to: UInt8.self)
                    let b = reference.data!.assumingMemoryBound(to: UInt8.self)
                    var difference = 0
                    for i in 0..<pixels where i % 4 != 3 { difference += abs(Int(a[i])-Int(b[i])) }
                    precondition(Double(difference) / Double(pixels / 4 * 3) < 2)
                }
                let page = doc.page(at: index)!
                let thumbnail = page.thumbnail(of: NSSize(width: 256, height: 320), for: .cropBox)
                precondition(thumbnail.tiffRepresentation != nil)
            }
            print("Checked", doc.pageCount, "PDF pages in", url.lastPathComponent)
        }
    }
}
