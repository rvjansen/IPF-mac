import SwiftUI

// Serialize large decodes. Paging rapidly discards obsolete requests before
// they allocate full-resolution image buffers.
actor DjVuDecoder {
    static let shared = DjVuDecoder()
    private weak var currentBook: Book?
    private let cache = NSCache<NSNumber, CGImage>()

    init() {
        cache.totalCostLimit = 96 * 1024 * 1024
    }

    func render(_ book: Book, _ index: Int) -> CGImage? {
        guard !Task.isCancelled, let handle = book.handle else { return nil }
        if currentBook !== book {
            cache.removeAllObjects()
            currentBook = book
        }
        let key = NSNumber(value: index)
        if let hit = cache.object(forKey: key) { return hit }
        var w = 0, h = 0
        var bits: Int32 = 0
        guard let pixels = withExtendedLifetime(book, {
            inf_djvu_raster(handle, index, &w, &h, &bits)
        }) else { return nil }
        let stride = (w * Int(bits) + 7) / 8
        let bytes = Data(bytesNoCopy: pixels, count: stride*h, deallocator: .free)
        guard let provider = CGDataProvider(data: bytes as CFData) else { return nil }
        let image = CGImage(width: w, height: h, bitsPerComponent: bits == 1 ? 1 : 8, bitsPerPixel: Int(bits),
                       bytesPerRow: stride, space: bits == 1 ? CGColorSpaceCreateDeviceGray() : CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: [], provider: provider, decode: nil,
                       shouldInterpolate: true, intent: .defaultIntent)
        if let image { cache.setObject(image, forKey: key, cost: bytes.count) }
        return image
    }
}

private struct Scan: NSViewRepresentable {
    let image: CGImage
    let dark: Bool

    // No intrinsic pixel dimensions: SwiftUI owns the displayed size.
    final class Canvas: NSView {
        var image: CGImage? { didSet { needsDisplay = true } }

        override func draw(_ dirtyRect: NSRect) {
            guard let image, let context = NSGraphicsContext.current?.cgContext else { return }
            context.interpolationQuality = .high
            context.draw(image, in: bounds)
        }
    }

    func makeNSView(context: Context) -> Canvas {
        let view = Canvas()
        view.wantsLayer = true
        view.layerContentsRedrawPolicy = .duringViewResize
        if dark { view.contentFilters = [PDFNightMode.filter()] }
        return view
    }

    func updateNSView(_ view: Canvas, context: Context) {
        if view.image !== image { view.image = image }
    }
}

private final class RenderedPage: ObservableObject {
    @Published var image: CGImage?
    @Published var loaded = false
}

struct DjVuPage: View {
    let book: Book
    let index: Int
    let size: CGFloat
    let dark: Bool
    @StateObject private var page = RenderedPage()

    static func displaySize(page: CGSize, in viewport: CGSize, zoom: CGFloat) -> CGSize {
        guard page.width > 0, page.height > 0 else { return .zero }
        let scale = min(viewport.width / page.width, viewport.height / page.height) * zoom
        return CGSize(width: page.width * scale, height: page.height * scale)
    }

    var body: some View {
        VStack {
            if let image = page.image {
                GeometryReader { area in
                    let pageSize = CGSize(width: image.width, height: image.height)
                    let target = Self.displaySize(page: pageSize, in: area.size, zoom: size / 16)
                    let scan = Scan(image: image, dark: dark)
                        .id(dark)
                        .frame(width: target.width, height: target.height)
                        .frame(minWidth: area.size.width, minHeight: area.size.height)
                    if size > 16 {
                        ScrollView([.horizontal, .vertical]) { scan }
                    } else {
                        scan
                    }
                }
                if let handle = book.handle, inf_get_page(handle, index)?.pointee.partial == 1 {
                    Text("DjVu foreground only · additional image layers omitted")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } else if page.loaded {
                Text("This DjVu page has no supported foreground image.")
                if let text = try? book.text(book.topics[index]), !text.isEmpty {
                    ScrollView { Text(text).textSelection(.enabled).padding() }
                }
            } else {
                ProgressView("Decoding page…")
            }
        }
        .task {
            let result = await DjVuDecoder.shared.render(book, index)
            guard !Task.isCancelled else { return }
            page.image = result
            page.loaded = true
            // Wait for navigation to settle before warming the next page.
            guard result != nil, index + 1 < book.topics.count else { return }
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled else { return }
            _ = await DjVuDecoder.shared.render(book, index + 1)
        }
    }
}
