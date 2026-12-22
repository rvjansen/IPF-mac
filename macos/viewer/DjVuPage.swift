import SwiftUI

// Called synchronously on the decoder actor. Copy only occasional snapshots:
// the engine continues writing into the same raster after the callback.
private final class DjVuPreview {
    let publish: @Sendable (CGImage) -> Void
    private var next = DispatchTime.now() + .milliseconds(200)

    init(_ publish: @escaping @Sendable (CGImage) -> Void) { self.publish = publish }

    static func image(_ bytes: Data, _ w: Int, _ h: Int, _ bits: Int32) -> CGImage? {
        let stride = (w * Int(bits) + 7) / 8
        guard let provider = CGDataProvider(data: bytes as CFData) else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: bits == 1 ? 1 : 8, bitsPerPixel: Int(bits),
                       bytesPerRow: stride, space: bits == 1 ? CGColorSpaceCreateDeviceGray() : CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: [], provider: provider, decode: nil,
                       shouldInterpolate: true, intent: .defaultIntent)
    }

    func update(_ pixels: UnsafePointer<UInt8>, _ w: Int, _ h: Int, _ bits: Int32) {
        let now = DispatchTime.now()
        guard now >= next, !Task.isCancelled else { return }
        next = now + .milliseconds(160)
        let count = ((w * Int(bits) + 7) / 8) * h
        let copy = Data(bytes: pixels, count: count)
        if let image = Self.image(copy, w, h, bits) { publish(image) }
    }
}

// A dedicated lane keeps speculative work out of the visible page's queue.
// Both lanes share completed images, never mutable dictionary or raster data.
actor DjVuDecoder {
    static let shared = DjVuDecoder()
    private let foreground = DjVuWorker()
    private let background = DjVuWorker()
    private weak var currentBook: Book?
    private let cache = NSCache<NSNumber, CGImage>()
    private var warming: (book: Book, index: Int, task: Task<CGImage?, Never>)?

    private init() {
        cache.totalCostLimit = 96 * 1024 * 1024
    }

    private func store(_ image: CGImage?, _ book: Book, _ index: Int) {
        guard currentBook === book, let image else { return }
        cache.setObject(image, forKey: NSNumber(value: index), cost: image.bytesPerRow * image.height)
    }

    func prefetch(_ book: Book, _ index: Int) async {
        guard !Task.isCancelled, currentBook === book, warming == nil,
              book.topics.indices.contains(index), cache.object(forKey: NSNumber(value: index)) == nil else { return }
        let task = Task(priority: .utility) { [background] in
            await background.decode(book, index, preview: nil)
        }
        warming = (book, index, task)
        let image = await task.value
        store(image, book, index)
        warming = nil
    }

    func render(_ book: Book, _ index: Int,
                preview: (@Sendable (CGImage) -> Void)? = nil) async -> CGImage? {
        guard !Task.isCancelled else { return nil }
        if currentBook !== book {
            cache.removeAllObjects()
            currentBook = book
        }
        if let hit = cache.object(forKey: NSNumber(value: index)) { return hit }
        if let warming, warming.book === book, warming.index == index {
            return await warming.task.value
        }
        let image = await foreground.decode(book, index, preview: preview)
        store(image, book, index)
        return image
    }
}

private actor DjVuWorker {
    func decode(_ book: Book, _ index: Int,
                preview: (@Sendable (CGImage) -> Void)?) -> CGImage? {
        guard !Task.isCancelled, let handle = book.handle else { return nil }
        var w = 0, h = 0
        var bits: Int32 = 0
        guard let pixels = withExtendedLifetime(book, {
            guard let preview else { return inf_djvu_raster(handle, index, &w, &h, &bits) }
            let sink = DjVuPreview(preview)
            return withExtendedLifetime(sink) {
                inf_djvu_progressive(handle, index, &w, &h, &bits, { context, pixels, width, height, depth in
                    guard let context, let pixels else { return }
                    let sink = Unmanaged<DjVuPreview>.fromOpaque(context).takeUnretainedValue()
                    sink.update(pixels, width, height, depth)
                }, Unmanaged.passUnretained(sink).toOpaque())
            }
        }) else { return nil }
        let stride = (w * Int(bits) + 7) / 8
        let bytes = Data(bytesNoCopy: pixels, count: stride*h, deallocator: .free)
        let image = DjVuPreview.image(bytes, w, h, bits)
        return image
    }
}

#if os(macOS)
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

#else
private struct Scan: View {
    let image: CGImage
    let dark: Bool

    var body: some View {
        Image(decorative: image, scale: 1).resizable().nightPaper(dark)
    }
}
#endif

@MainActor private final class RenderedPage: ObservableObject {
    @Published var image: CGImage?
    @Published var loaded = false
    @Published var text: String?
}

struct DjVuPage: View {
    let book: Book
    let index: Int
    let size: CGFloat
    let dark: Bool
    @StateObject private var page = RenderedPage()

    static func previewText(_ book: Book, _ index: Int) -> String? {
        guard let raw = try? book.text(book.topics[index]) else { return nil }
        let text = raw.replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: .newlines).joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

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
            } else if let text = page.text {
                if page.loaded {
                    Text("This DjVu page has no supported foreground image.")
                } else {
                    ProgressView("Loading scan…").controlSize(.small)
                }
                ScrollView {
                    Text(text).font(.system(size: size)).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading).padding()
                }
                .environment(\.colorScheme, dark ? .dark : .light)
                .background(dark ? Color(white: 0.13) : Color.white)
            } else if page.loaded {
                Text("This DjVu page has no supported foreground image.")
            } else {
                ProgressView("Decoding page…")
            }
        }
        .task {
            let text = Self.previewText(book, index)
            // Keep readable OCR in place until the complete scan is ready.
            let delay = Task { @MainActor in
                guard let text else { return }
                try await Task.sleep(nanoseconds: 100_000_000)
                if !page.loaded { page.text = text }
            }
            let progress: @Sendable (CGImage) -> Void = { [page] image in
                Task { @MainActor in
                    guard !page.loaded else { return }
                    page.image = image
                }
            }
            let result = await DjVuDecoder.shared.render(book, index, preview: text == nil ? progress : nil)
            delay.cancel()
            guard !Task.isCancelled else { return }
            page.text = result == nil ? text : nil
            page.image = result
            page.loaded = true
        }
        .task(priority: .utility) {
            // Start the neighbour even when the visible scan is still decoding.
            guard index + 1 < book.topics.count else { return }
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled else { return }
            await DjVuDecoder.shared.prefetch(book, index + 1)
        }
    }
}
