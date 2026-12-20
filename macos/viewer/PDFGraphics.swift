import PDFKit
import ImageIO

// Keep PDFKit navigation, selection and accessibility on engine-drawn pages.
final class GraphicsDocument: PDFDocument, PDFDocumentDelegate {
    fileprivate var lists = [String?]()
    fileprivate var source = Data()
    fileprivate let cache = NSCache<NSNumber, CGImage>()

    static func open(_ url: URL, book: Book) -> PDFDocument? {
        guard let handle = book.handle else { return book.nativePDF }
        guard let doc = GraphicsDocument(url: url) else { return nil }
        doc.lists = book.topics.indices.map { index in
            guard let list = inf_get_page(handle, index)?.pointee.drawing else { return nil }
            return String(cString: list)
        }
        doc.source = (try? Data(contentsOf: url, options: .mappedIfSafe)) ?? Data()
        doc.cache.totalCostLimit = 64 << 20
        doc.delegate = doc
        return doc
    }

    func classForPage() -> AnyClass { GraphicsPage.self }
}

final class GraphicsPage: PDFPage {
    private static let arity: [Substring: Int] = [
        "save": 0, "restore": 0, "matrix": 6, "jpeg": 4, "fax4": 4,
        "move": 2, "line": 2, "curve": 6, "rect": 4, "close": 0, "discard": 0,
        "width": 1, "fillRGB": 3, "strokeRGB": 3, "stroke": 0, "fill": 0,
        "evenFill": 0, "both": 0, "evenBoth": 0
    ]

    override func draw(with box: PDFDisplayBox, to context: CGContext) {
        if !render(box, context) { super.draw(with: box, to: context) }
    }

    func render(_ box: PDFDisplayBox, _ c: CGContext) -> Bool {
        guard let doc = document as? GraphicsDocument, annotations.isEmpty else { return false }
        let index = doc.index(for: self)
        guard doc.lists.indices.contains(index), let list = doc.lists[index] else { return false }
        // Validate and decode before painting so fallback never overlays a partial page.
        var commands = [(Substring, [CGFloat])]()
        var image: CGImage?
        for command in list.split(separator: ";") {
            let fields = command.split(separator: " ")
            guard let op = fields.first else { return false }
            let a = fields.dropFirst().compactMap { Double($0).map { CGFloat($0) } }
            guard Self.arity[op] == a.count, a.count == fields.count-1, a.allSatisfy({ $0.isFinite && abs($0) <= 268435456 }) else { return false }
            if op == "jpeg" || op == "fax4" {
                let key = NSNumber(value: index)
                image = doc.cache.object(forKey: key)
                if image == nil {
                    guard let decoded = decode(doc.source, a.map { Int($0) }, fax: op == "fax4") else { return false }
                    doc.cache.setObject(decoded, forKey: key, cost: decoded.height * decoded.bytesPerRow)
                    image = decoded
                }
            }
            commands.append((op, a))
        }
        c.saveGState()
        defer { c.restoreGState() }
        transform(c, for: box)
        c.clip(to: bounds(for: box))
        c.beginPath()
        defer { c.beginPath() }
        for (op, a) in commands {
            switch op {
            case "save": c.saveGState()
            case "restore": c.restoreGState()
            case "matrix": c.concatenate(CGAffineTransform(a: a[0], b: a[1], c: a[2], d: a[3], tx: a[4], ty: a[5]))
            case "jpeg", "fax4": c.draw(image!, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            case "move": c.move(to: CGPoint(x: a[0], y: a[1]))
            case "line": c.addLine(to: CGPoint(x: a[0], y: a[1]))
            case "curve": c.addCurve(to: CGPoint(x: a[4], y: a[5]), control1: CGPoint(x: a[0], y: a[1]), control2: CGPoint(x: a[2], y: a[3]))
            case "rect": c.addRect(CGRect(x: a[0], y: a[1], width: a[2], height: a[3]))
            case "close": c.closePath()
            case "discard": c.beginPath()
            case "width": c.setLineWidth(a[0])
            case "fillRGB": c.setFillColor(red: a[0], green: a[1], blue: a[2], alpha: 1)
            case "strokeRGB": c.setStrokeColor(red: a[0], green: a[1], blue: a[2], alpha: 1)
            case "stroke": c.strokePath()
            case "fill": c.fillPath()
            case "evenFill": c.fillPath(using: .evenOdd)
            case "both": c.drawPath(using: .fillStroke)
            case "evenBoth": c.drawPath(using: .eoFillStroke)
            default: return false
            }
        }
        return true
    }

    private func decode(_ source: Data, _ a: [Int], fax: Bool) -> CGImage? {
        let offset = a[0], length = a[1], w = a[2], h = a[3]
        guard offset >= 0, length > 0, offset + length <= source.count else { return nil }
        var data = Data()
        if fax {
            // ImageIO accepts a single TIFF strip containing the untouched Group 4 stream.
            let tags = [(256,4,w), (257,4,h), (258,3,1), (259,3,4), (262,3,0),
                        (273,4,8+2+9*12+4), (277,3,1), (278,4,h), (279,4,length)]
            func put<T: FixedWidthInteger>(_ value: T) {
                withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
            }
            put(UInt16(0x4949))
            put(UInt16(42))
            put(UInt32(8))
            put(UInt16(tags.count))
            for (tag, type, value) in tags {
                put(UInt16(tag))
                put(UInt16(type))
                put(UInt32(1))
                put(UInt32(value))
            }
            put(UInt32(0))
        }
        data.append(source[offset..<offset+length])
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              props[kCGImagePropertyPixelWidth] as? Int == w,
              props[kCGImagePropertyPixelHeight] as? Int == h else { return nil }
        return CGImageSourceCreateImageAtIndex(src, 0, nil)
    }
}
