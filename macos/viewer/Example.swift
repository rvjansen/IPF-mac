import Foundation

// Minimal client of libinf.dylib. No viewer sources or crexx runtime setup.
func printFirstTopic(_ path: String) throws {
    var status: Int32 = 0
    guard let book = inf_open(path, &status) else {
        throw NSError(domain: "inf_open", code: Int(status))
    }
    defer { inf_close(book) }

    guard let page = inf_get_page(book, 0)?.pointee else { throw CocoaError(.fileReadCorruptFile) }
    print(inf_topic_count(book), "topics")
    print(String(cString: page.title))
    print(String(cString: page.text))
}

for path in CommandLine.arguments.dropFirst() {
    try printFirstTopic(path)
}
