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

    // A live Page embeds scroll views and selectable text in the sidebar.
    // Draw only the visible portion of a topic, on the thumbnail worker.
    private func topicImage(_ book: Book, _ index: Int, size: CGSize) -> CGImage? {
        let topic = book.topics[index]
        guard let blocks = try? book.blocks(topic),
              let canvas = CGContext(data: nil, width: Int(size.width), height: Int(size.height),
                                     bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                     bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        canvas.setFillColor(CGColor.white)
        canvas.fill(CGRect(origin: .zero, size: size))
        canvas.scaleBy(x: 0.4, y: 0.4)
        var top: CGFloat = 744
        func draw(_ text: String, font: NSFont, fixed: Bool = false) {
            let style = NSMutableParagraphStyle()
            style.lineBreakMode = fixed ? .byClipping : .byWordWrapping
            style.lineSpacing = fixed ? 0 : 5
            let string = NSAttributedString(string: text, attributes: [
                .font: font, .foregroundColor: NSColor.black, .paragraphStyle: style
            ])
            let setter = CTFramesetterCreateWithAttributedString(string)
            let bounds = CGRect(x: 36, y: 36, width: 528, height: top - 36)
            let frame = CTFramesetterCreateFrame(setter, CFRange(), CGPath(rect: bounds, transform: nil), nil)
            CTFrameDraw(frame, canvas)
            let count = CFArrayGetCount(CTFrameGetLines(frame))
            guard count > 0 else { top = 0; return }
            var last = CGPoint.zero
            CTFrameGetLineOrigins(frame, CFRange(location: count - 1, length: 1), &last)
            top = bounds.minY + last.y - font.leading + font.descender - 18
        }
        draw("TOPIC \(index + 1) OF \(book.topics.count)", font: .boldSystemFont(ofSize: 11))
        draw(topic.title, font: .boldSystemFont(ofSize: 26))
        for block in blocks {
            guard top > 36, !Task.isCancelled else { break }
            if let offset = block.image, let image = try? book.bitmap(at: offset) {
                let width = CGFloat(image.width)
                let scale = block.imageFit ? min(1, 528 / width) : 1
                let height = CGFloat(image.height) * scale
                canvas.draw(image, in: CGRect(x: 36, y: top - height, width: width * scale, height: height))
                top -= height + 18
            } else {
                let text = String(block.text.prefix(4096))
                let body = block.reflow ? text.split(separator: "\n").map { $0.drop(while: { $0 == " " }) }.joined(separator: " ") : text
                draw(body, font: block.fixed ? .monospacedSystemFont(ofSize: 16, weight: .regular) : .systemFont(ofSize: 16),
                     fixed: block.fixed)
            }
        }
        return canvas.makeImage()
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
        } else if !book.isDjVu {
            image = topicImage(book, index, size: size)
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
            preview.frame(width: 120, height: 156)
                .task(priority: .utility) {
                    try? await Task.sleep(nanoseconds: 150_000_000)
                    guard !Task.isCancelled else { return }
                    state.image = await loader.image(for: book, index: index)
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
