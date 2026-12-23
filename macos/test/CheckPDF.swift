import PDFKit
import CoreImage
import Metal

@main struct CheckPDF {
    // Move the classic cross-reference table past the old and new limits using
    // a sparse gap. Object offsets stay unchanged and the fixture stays small.
    static func checkLargePDF(_ source: URL, offset: UInt64, native: Bool) throws {
        let data = try Data(contentsOf: source)
        let xref = data.range(of: Data("xref\n".utf8))!.lowerBound
        let trailer = data.range(of: Data("startxref\n".utf8))!.upperBound
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".pdf")
        try data.prefix(xref).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let file = try FileHandle(forWritingTo: url)
        try file.seek(toOffset: offset)
        try file.write(contentsOf: data[xref..<trailer])
        try file.write(contentsOf: Data("\(offset)\n%%EOF\n".utf8))
        try file.close()

        let book = try Book(url: url)
        let doc = GraphicsDocument.open(url, book: book)
        precondition((book.nativePDF != nil) == native && doc?.pageCount == 2)
        let text = try book.text(book.topics[1])
        precondition(text.contains("Second page"))
    }

    @MainActor static func main() async throws {
        precondition(PDFAppearance.automatic.interfaceScheme == nil)
        precondition(PDFAppearance.light.interfaceScheme == .light)
        precondition(PDFAppearance.dark.interfaceScheme == .dark)
        precondition(PDFAppearance.lightPages.interfaceScheme == .dark)
        precondition(PDFAppearance.automatic.isDark(in: .dark))
        precondition(!PDFAppearance.automatic.isDark(in: .light))
        precondition(!PDFAppearance.light.isDark(in: .dark))
        precondition(PDFAppearance.dark.isDark(in: .light))
        precondition(!PDFAppearance.lightPages.isDark(in: .dark))
        for path in CommandLine.arguments.dropFirst() {
            let url = URL(fileURLWithPath: path)
            if url.lastPathComponent == "pages.pdf" {
                try checkLargePDF(url, offset: 256 << 20, native: false)
                try checkLargePDF(url, offset: 1 << 30, native: true)
            }
            let book = try Book(url: url)
            guard let doc = GraphicsDocument.open(url, book: book) else { throw Book.Failure.malformed }
            precondition(book.isPDF && doc.pageCount == book.topics.count)
            if url.lastPathComponent == "pages.pdf" {
                precondition(book.sidebarContents(pdf: doc).map(\.index) == [1])
                let unmarked = PDFDocument()
                unmarked.insert(PDFPage(), at: 0)
                precondition(book.sidebarContents(pdf: unmarked).isEmpty)
                let loader = ThumbnailLoader(pdfURL: url)
                let image = await loader.image(for: book, index: 0)
                precondition(image != nil && image!.width < image!.height)
            }
            let vector = url.lastPathComponent == "vector.pdf"
            checkDark(doc, index: vector || doc.pageCount > 300 ? doc.pageCount / 2 : 0, vector: vector)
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

    @MainActor static func checkDark(_ doc: PDFDocument, index: Int, vector: Bool) {
        let view = PDFView()
        PDFNightMode.install(on: view)
        guard let device = MTLCreateSystemDefaultDevice() else {
            // Headless builds can still check the filter installed on the PDF view.
            let data = view.contentFilters[0].value(forKey: "inputCubeData") as! Data
            let white = data.count - 4 * MemoryLayout<Float>.size
            precondition(data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: white, as: Float.self) } < 0.02)
            precondition(data.withUnsafeBytes { $0.loadUnaligned(as: Float.self) } > 0.7)
            print("No Metal device, checked paper and ink endpoints only")
            return
        }
        let renderer = CIContext(mtlDevice: device)
        func filtered(_ input: CGContext) -> [UInt8] {
            let filter = view.contentFilters[0].copy() as! CIFilter
            filter.setValue(CIImage(cgImage: input.makeImage()!), forKey: kCIInputImageKey)
            let image = filter.outputImage!
            var bytes = [UInt8](repeating: 0, count: input.width * input.height * 4)
            renderer.render(image, toBitmap: &bytes, rowBytes: input.width * 4,
                            bounds: image.extent, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
            return bytes
        }
        view.document = doc
        let page = doc.page(at: index)!
        let bounds = page.bounds(for: view.displayBox)
        let ctx = CGContext(data: nil, width: 600, height: 800, bitsPerComponent: 8,
                            bytesPerRow: 2400, space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.scaleBy(x: 600 / bounds.width, y: 800 / bounds.height)
        // PDFKit can expose a blank page before any content is ready.
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(bounds)
        let placeholder = filtered(ctx)
        precondition((20...40).contains(placeholder[0]) && placeholder[3] == 255)
        view.draw(page, to: ctx)
        let pixels = filtered(ctx)
        var paper = 0, ink = 0, red = 0
        for i in stride(from: 0, to: 600 * 800 * 4, by: 4) {
            if pixels[i] == placeholder[0] { paper += 1 }
            if pixels[i] > 190 && pixels[i+1] > 190 { ink += 1 }
            if pixels[i] > 240 && pixels[i+1] < 10 { red += 1 }
        }
        if vector {
            // A partial redraw at 2x must match the corresponding full-page pixels.
            let tile = CGContext(data: nil, width: 200, height: 200, bitsPerComponent: 8,
                                 bytesPerRow: 800, space: CGColorSpaceCreateDeviceRGB(),
                                 bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            tile.translateBy(x: -80, y: -40)
            tile.scaleBy(x: 2, y: 2)
            tile.setFillColor(gray: 1, alpha: 1)
            tile.fill(bounds)
            view.draw(page, to: tile)
            let sample = filtered(tile)
            for row in 0..<200 {
                let start = (560 + row) * 2400 + 80 * 4
                precondition(pixels[start..<start+800].elementsEqual(sample[row*800..<row*800+800]))
            }
        }
        precondition(paper > 200000 && ink > 10 && (!vector || red > 10000), String(describing: [paper, ink, red, Int(placeholder[0])]))
    }
}
