import Foundation

@main struct CheckDjVu {
    static func pixels(_ book: Book, _ index: Int) async -> Data {
        var width = 0, height = 0
        var bits: Int32 = 0
        let image = inf_djvu_raster(book.handle, index, &width, &height, &bits)
        precondition(bits == 24)
        return Data(bytesNoCopy: image!, count: width * height * 3, deallocator: .free)
    }

    @MainActor static func main() async throws {
        for count in 1...9 {
            for paired in [false, true] {
                for cover in [false, true] {
                    let layout = PageLayout(count: count, paired: paired, separateCover: cover)
                    var visited = [Int]()
                    var current: Int? = 0
                    var previous: Int?
                    while let i = current {
                        let pages = layout.pages(at: i)
                        precondition(pages.first == i && pages.count <= (paired ? 2 : 1))
                        precondition(layout.destination(from: i, by: -1) == previous)
                        for page in pages { precondition(layout.pages(at: page) == pages) }
                        visited.append(contentsOf: pages)
                        previous = i
                        current = layout.destination(from: i, by: 1)
                    }
                    precondition(visited == Array(0..<count))
                }
            }
        }
        let portrait = CGSize(width: 2760, height: 4490)
        let viewport = CGSize(width: 700, height: 600)
        let fitted = DjVuPage.displaySize(page: portrait, in: viewport, zoom: 1)
        precondition(abs(fitted.height - 600) < 0.001 && abs(fitted.width - 368.82) < 0.1)
        let landscape = CGSize(width: 2400, height: 1200)
        precondition(DjVuPage.displaySize(page: landscape, in: viewport, zoom: 1) == CGSize(width: 700, height: 350))
        precondition(DjVuPage.displaySize(page: portrait, in: viewport, zoom: 2).height == fitted.height * 2)
        for path in CommandLine.arguments.dropFirst() {
            let book = try Book(url: URL(fileURLWithPath: path))
            precondition(book.isDjVu && !book.isPDF)
            let sidebar = book.sidebarContents(pdf: nil)
            precondition(sidebar.map(\.index) == (path.hasSuffix("bundle.djvu") ? [0, 1] : []))
            let loader = ThumbnailLoader(pdfURL: nil)
            let preview = await loader.image(for: book, index: 0)
            precondition(preview != nil && preview!.width <= 240 && preview!.height <= 312)
            let rows = book.contents
            precondition(rows.allSatisfy { book.topics.indices.contains($0.index) })
            if path.hasSuffix("bundle.djvu") {
                precondition(rows.map(\.level) == [1, 2])
                precondition(DjVuPage.previewText(book, 0) == "Hello")
                precondition(DjVuPage.previewText(book, 1) == "Café")
                let hits = try await book.search("Hello")
                precondition(hits.first?.index == 0)
                let md = String(decoding: try await book.markdown(), as: UTF8.self)
                precondition(md.contains("Café"))
            }
            if path.hasSuffix("bundle.djvu") {
                // Check simultaneous decodes with different page rotations.
                let decoder = DjVuDecoder.shared
                let original = await decoder.render(book, 0)
                await decoder.prefetch(book, 1)
                let warmed = await decoder.render(book, 1)
                let again = await decoder.render(book, 1)
                precondition(original != nil && warmed != nil && warmed === again)
                for _ in 0..<12 {
                    async let first = pixels(book, 0)
                    async let second = pixels(book, 1)
                    let (a, b) = await (first, second)
                    precondition(a == original!.dataProvider!.data! as Data)
                    precondition(b == warmed!.dataProvider!.data! as Data)
                }
            }
            for i in Set([0, book.topics.count / 2, book.topics.count-1]) {
                let image = await DjVuDecoder.shared.render(book, i)
                precondition(image != nil && [1, 24].contains(image!.bitsPerPixel))
                if path.hasSuffix("single.djv") { precondition(image?.bitsPerPixel == 1) }
                if path.hasSuffix("bundle.djvu") { precondition(image?.bitsPerPixel == 24) }
                let cached = await DjVuDecoder.shared.render(book, i)
                precondition(image === cached)
            }
            print("Checked DjVu foreground, cache and navigation", book.topics.count, "pages,", rows.count, "contents entries")
        }
    }
}
