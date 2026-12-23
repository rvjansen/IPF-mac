import SwiftUI
import PDFKit

extension Book {
    func sidebarContents(pdf: PDFDocument?) -> [Topic] {
        if let pdf { return pdf.contentsRows() }
        // Book.contents falls back to synthetic page titles for unmarked scans.
        if isDjVu {
            var count = 0
            guard let handle, inf_bookmarks(handle, &count) != nil, count > 0 else { return [] }
        }
        return contents
    }
}

// One cache per open document. Keep PDFKit rendering separate from the live PDFView.
actor ThumbnailLoader {
    private let pdfURL: URL?
    private var pdf: PDFDocument?
    private let cache = NSCache<NSNumber, CGImage>()

    init(pdfURL: URL?) {
        self.pdfURL = pdfURL
        cache.totalCostLimit = 12 << 20
    }

    func image(for book: Book, index: Int) async -> CGImage? {
        let key = NSNumber(value: index)
        if let hit = cache.object(forKey: key) { return hit }
        guard !Task.isCancelled else { return nil }
        let size = CGSize(width: 240, height: 312)
        let image: CGImage?
        if let pdfURL {
            if pdf == nil { pdf = PDFDocument(url: pdfURL) }
            let preview = pdf?.page(at: index)?.thumbnail(of: size, for: .cropBox)
            image = preview?.cgImage(forProposedRect: nil, context: nil, hints: nil)
        } else {
            guard let scan = await DjVuDecoder.shared.render(book, index), !Task.isCancelled else { return nil }
            let scale = min(size.width / CGFloat(scan.width), size.height / CGFloat(scan.height), 1)
            let width = max(1, Int(CGFloat(scan.width) * scale))
            let height = max(1, Int(CGFloat(scan.height) * scale))
            guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
            context.interpolationQuality = .high
            context.draw(scan, in: CGRect(x: 0, y: 0, width: width, height: height))
            image = context.makeImage()
        }
        if let image { cache.setObject(image, forKey: key, cost: image.bytesPerRow * image.height) }
        return image
    }
}

struct ThumbnailRow: View {
    let book: Book
    let index: Int
    let loader: ThumbnailLoader
    let dark: Bool
    private final class Preview: ObservableObject {
        @Published var image: CGImage?
    }
    @StateObject private var state = Preview()

    @ViewBuilder private var preview: some View {
        if let image = state.image {
            let page = Image(decorative: image, scale: 1).resizable().scaledToFit()
            if dark { page.colorInvert().hueRotation(.degrees(180)).contrast(0.78) }
            else { page }
        } else {
            Image(systemName: "doc").foregroundStyle(.secondary)
        }
    }

    var body: some View {
        VStack(spacing: 5) {
            if book.isPDF || book.isDjVu {
                preview.frame(width: 120, height: 156)
                    .task(priority: .utility) {
                        try? await Task.sleep(nanoseconds: 150_000_000)
                        guard !Task.isCancelled else { return }
                        state.image = await loader.image(for: book, index: index)
                    }
            } else {
                Page(book: book, index: index, size: 16, mono: false, query: "")
                    .frame(width: 600, height: 780)
                    .foregroundStyle(.primary)
                    .environment(\.colorScheme, dark ? .dark : .light)
                    .scaleEffect(0.2)
                    .frame(width: 120, height: 156)
                    .clipped()
                    .allowsHitTesting(false)
            }
            Text("Page \(index + 1)").font(.caption.monospacedDigit())
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Page \(index + 1)")
    }
}
