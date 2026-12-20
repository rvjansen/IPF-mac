import SwiftUI
import PDFKit

// PDFKit hosts the engine-drawn pages and handles selection and navigation.
struct PDFPageView: NSViewRepresentable {
    let document: PDFDocument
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
        view.displayMode = .singlePage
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
