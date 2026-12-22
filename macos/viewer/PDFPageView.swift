import SwiftUI
import PDFKit
import CoreImage

// PDFKit hosts the engine-drawn pages and handles selection and navigation.
struct PDFPageView: NSViewRepresentable {
    let document: PDFDocument
    let dark: Bool
    let paired: Bool
    let index: Int
    let size: CGFloat
    let query: String
    let navigate: (Int) -> Void

    final class Coordinator: NSObject {
        var navigate: (Int) -> Void
        var updating = false
        var lastSize: CGFloat = 0
        var query = ""
        init(_ navigate: @escaping (Int) -> Void) { self.navigate = navigate }

        @objc func pageChanged(_ note: Notification) {
            guard !updating, let view = note.object as? PDFView,
                  let doc = view.document, let page = view.currentPage else { return }
            let target = doc.index(for: page)
            guard target < doc.pageCount else { return }
            DispatchQueue.main.async { [weak self, weak view] in
                if view?.currentPage === page { self?.navigate(target) }
            }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(navigate) }

    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
        if dark { PDFNightMode.install(on: view) }
        view.displayMode = paired ? .twoUp : .singlePage
        view.displaysAsBook = false
        view.document = document
        view.autoScales = true
        NotificationCenter.default.addObserver(context.coordinator, selector: #selector(Coordinator.pageChanged),
                                               name: .PDFViewPageChanged, object: view)
        return view
    }

    func updateNSView(_ view: PDFView, context: Context) {
        guard let page = document.page(at: index) else { return }
        let state = context.coordinator
        state.navigate = navigate
        state.updating = true
        defer { state.updating = false }
        let changed = view.currentPage !== page
        if changed { view.go(to: page) }
        if state.lastSize != size || changed {
            state.lastSize = size
            view.autoScales = size == 16
            if !view.autoScales { view.scaleFactor = view.scaleFactorForSizeToFit * size / 16 }
        }
        if changed || query != state.query {
            state.query = query
            view.highlightedSelections = []
            if !query.isEmpty, let text = page.string {
                let range = (text as NSString).range(of: query, options: [.caseInsensitive, .diacriticInsensitive])
                if range.location != NSNotFound, let selection = page.selection(for: range) {
                    selection.color = .systemYellow.withAlphaComponent(0.5)
                    view.highlightedSelections = [selection]
                }
            }
        }
    }
}

extension PDFDocument {
    // Row identity is separate from the destination. Several headings can
    // start on one page, and the outline need not follow page order.
    func contentsRows() -> [Book.Topic] {
        var rows = [Book.Topic]()
        guard let root = outlineRoot else { return rows }
        var pending = [(root, 1)]
        var visited = Set<ObjectIdentifier>()
        while let (item, level) = pending.popLast(), visited.count < 65535 {
            guard visited.insert(ObjectIdentifier(item)).inserted else { continue }
            var childLevel = level
            if let page = item.destination?.page ?? (item.action as? PDFActionGoTo)?.destination.page,
               let label = item.label?.trimmingCharacters(in: .whitespacesAndNewlines), !label.isEmpty {
                let i = index(for: page)
                if i < pageCount {
                    rows.append(Book.Topic(index: i, title: "\(i+1) · \(label)", hidden: false, level: level))
                    childLevel = min(level + 1, 64)
                }
            }
            for i in (0..<min(item.numberOfChildren, 65535-pending.count)).reversed() {
                if let child = item.child(at: i) { pending.append((child, childLevel)) }
            }
        }
        return rows
    }
}

enum PDFAppearance: String, CaseIterable {
    case automatic = "Automatic", light = "Light", dark = "Dark"

    case lightPages = "Dark Interface, Light Pages"

    var interfaceScheme: ColorScheme? {
        switch self {
        case .automatic: return nil
        case .light: return .light
        case .dark, .lightPages: return .dark
        }
    }

    func isDark(in scheme: ColorScheme) -> Bool {
        self == .dark || (self == .automatic && scheme == .dark)
    }
}

// Keep the filter on the view while PDFKit replaces its page layers. The
// empty white backing and the finished paper then have the same dark colour.
enum PDFNightMode {
    @MainActor static func install(on view: PDFView) {
        view.wantsLayer = true
        view.backgroundColor = .white
        view.contentFilters = [filter()]
    }

    private static let dimension = 64
    private static let cube: Data = {
        // Core Image works in linear RGB. Calculate ink and paper in sRGB
        // so the antialiased edges of letters keep their original contrast.
        func linear(_ v: Float) -> Float {
            v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        let axis = (0..<dimension).map { Float($0) / Float(dimension - 1) }
        let srgb = axis.map { $0 <= 0.0031308 ? 12.92 * $0 : 1.055 * pow($0, 1 / 2.4) - 0.055 }
        var values = [Float]()
        values.reserveCapacity(dimension * dimension * dimension * 4)
        for b in srgb {
            for g in srgb {
                for r in srgb {
                    let spread = max(r,g,b) - min(r,g,b)
                    let colour = min(1, max(0, (spread * 255 - 36) / 40))
                    let gray = (226 - (r + 2*g + b) * 49) / 255
                    for channel in [r,g,b] {
                        values.append(linear(gray + (channel - gray) * colour))
                    }
                    values.append(1)
                }
            }
        }
        return values.withUnsafeBytes { Data($0) }
    }()

    static func filter() -> CIFilter {
        CIFilter(name: "CIColorCube", parameters: [
            "inputCubeDimension": dimension, "inputCubeData": cube
        ])!
    }
}
