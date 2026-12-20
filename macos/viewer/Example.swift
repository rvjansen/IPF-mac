import Foundation

// Minimal client of libinf.dylib. No viewer sources or crexx runtime setup.
func printFirstTopic(_ path: String) throws {
    var status: Int32 = 0
    guard let book = inf_open(path, &status) else {
        throw NSError(domain: "inf_open", code: Int(status))
    }
    defer { inf_close(book) }

    let page = UInt32(inf_code_page(book))
    var encoding = String.Encoding.utf8
    if page != 0 && page != 65001 {
        let cf = CFStringConvertWindowsCodepageToEncoding(page)
        guard cf != kCFStringEncodingInvalidId else { throw CocoaError(.fileReadUnknownStringEncoding) }
        encoding = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cf))
    }
    func string(_ bytes: UnsafePointer<CChar>?) throws -> String {
        guard let bytes, let value = String(cString: bytes, encoding: encoding) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return value
    }

    print(inf_topic_count(book), "topics")
    let title = try string(inf_topic_title(book, 0))
    let text = try string(inf_topic_text(book, 0))
    print(title)
    print(text)
}

for path in CommandLine.arguments.dropFirst() {
    try printFirstTopic(path)
}
