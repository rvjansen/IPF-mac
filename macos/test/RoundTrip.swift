import Foundation

@main struct RoundTrip {
    static func main() throws {
        let books = try CommandLine.arguments.dropFirst().map { try Book(url: URL(fileURLWithPath: $0)) }
        let bytes = try CommandLine.arguments.dropFirst().map { try Book.Bytes(data: Data(contentsOf: URL(fileURLWithPath: $0))) }
        let a = books[0], b = books[1]
        precondition(a.title == b.title && a.topics.count == b.topics.count)
        precondition(a.codePage == b.codePage)
        for field in [22, 34, 44] {
            let before = try bytes[0].word(field), after = try bytes[1].word(field)
            precondition(before == after, "Resource or index count changed at field \(field)")
        }
        let n = try bytes[0].word(22)
        let first = try bytes[0].offset(24), second = try bytes[1].offset(24)
        for i in 0..<(n * 2) {
            let original = try bytes[0].word(first + i * 2)
            let recovered = try bytes[1].word(second + i * 2)
            precondition(original == recovered, "Resource map changed")
        }
        var pictures = Set<Int>()
        var linkCount = 0
        for (i, pair) in zip(a.topics, b.topics).enumerated() {
            let (left, right) = pair
            let name = "Topic \(i+1) (\(left.title))"
            precondition(left.title == right.title && left.level == right.level && left.hidden == right.hidden, name)
            var autoA = [Int](), autoB = [Int]()
            let x = try a.blocks(left) { autoA.append($0) }
            let y = try b.blocks(right) { autoB.append($0) }
            precondition(autoA == autoB, "Automatic links changed in \(name)")
            precondition(x.flatMap(\.links).map(\.target) == y.flatMap(\.links).map(\.target), "Links changed in \(name)")
            if ProcessInfo.processInfo.environment["INF_STRICT"] == "1" {
                precondition(x.count == y.count, "Block count changed in \(name)")
                for (u, v) in zip(x, y) {
                    precondition(u.text == v.text && u.fixed == v.fixed, "Layout changed in \(name)")
                    precondition(u.imageFit == v.imageFit, "Image fit changed in \(name)")
                    precondition((u.image == nil) == (v.image == nil), "Image moved in \(name)")
                    precondition(u.links.map(\.target) == v.links.map(\.target) &&
                                 u.links.map(\.range) == v.links.map(\.range), "Link range changed in \(name)")
                }
            }
            linkCount += x.flatMap(\.links).count
            precondition(x.filter(\.fixed).map(\.text) == y.filter(\.fixed).map(\.text), "Fixed text changed in \(name)")
            let textA = x.map(\.text).joined().filter { !$0.isWhitespace }
            let textB = y.map(\.text).joined().filter { !$0.isWhitespace }
            precondition(textA == textB, "Text changed in \(name)")
            let imgs = x.compactMap(\.image), rebuilt = y.compactMap(\.image)
            precondition(imgs.count == rebuilt.count, "Missing picture in \(name)")
            for (original, copy) in zip(imgs, rebuilt) {
                pictures.insert(original)
                let before = try a.bitmapFile(at: original), after = try b.bitmapFile(at: copy)
                precondition(before == after, "Picture changed in \(name)")
            }
        }
        print("Verified \(a.topics.count) topics, \(linkCount) link spans, \(pictures.count) images")
    }
}
