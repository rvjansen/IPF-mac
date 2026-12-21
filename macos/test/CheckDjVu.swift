import Foundation

@main struct CheckDjVu {
    @MainActor static func main() async throws {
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
            let rows = book.contents
            precondition(rows.allSatisfy { book.topics.indices.contains($0.index) })
            if path.hasSuffix("bundle.djvu") {
                precondition(rows.map(\.level) == [1, 2])
                let hits = try await book.search("Hello")
                precondition(hits.first?.index == 0)
                let md = String(decoding: try await book.markdown(), as: UTF8.self)
                precondition(md.contains("Café"))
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
