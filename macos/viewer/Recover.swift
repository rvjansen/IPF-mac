import Foundation

extension Book {
    // Pass UTF-8 fields directly to the embedded VM. There is no shell or
    // process argument limit. Keep storage alive until the VM returns.
    private struct ExportFields {
        var bytes = [CChar]()
        var starts = [Int]()

        mutating func add(_ field: String) throws {
            guard !field.utf8.contains(0) else { throw Failure.malformed }
            guard bytes.count + field.utf8.count < 64 * 1024 * 1024 else { throw Failure.tooLarge }
            starts.append(bytes.count)
            bytes.append(contentsOf: field.utf8CString)
        }

        mutating func render() throws -> Data {
            var status: Int32 = 0
            let result = bytes.withUnsafeMutableBufferPointer { buffer in
                var args = starts.map { buffer.baseAddress?.advanced(by: $0) }
                return inf_export_project(Int32(args.count), &args, &status)
            }
            guard let result else { throw status == INF_LIMIT ? Failure.tooLarge : Failure.malformed }
            return Data(bytesNoCopy: result, count: strlen(result), deallocator: .free)
        }
    }

    // Decode the two additional HSP tables needed only during export.
    private func exportMetadata(_ fields: inout ExportFields) throws {
        let count = try bytes.word(22), start = try bytes.offset(24)
        for n in 0..<count {
            let topic = try bytes.word(start + (count + n) * 2)
            let number = try bytes.word(start + n * 2)
            try fields.add("R \(topic+1) \(number)")
        }
        for header in [34, 44] {
            var p = try bytes.offset(header+2)
            for i in 0..<(try bytes.word(header)) {
                let end = try p + 5 + bytes.byte(p)
                let flags = try bytes.byte(p+1)
                let topic = try bytes.word(p+3)
                var start = p + 5
                if flags & 128 != 0 { start += try 1 + bytes.byte(start) }
                guard start <= end, end <= bytes.data.count else { throw Failure.malformed }
                try fields.add("I \(topic+1) \(flags) \(header) \(i)")
                try fields.add(String(data: bytes.data[start..<end], encoding: sourceEncoding) ?? "")
                p = try end + 4 * bytes.byte(p+2)
            }
        }
    }

    @discardableResult
    func recover(to folder: URL) throws -> String {
        guard !isBookManager else { throw Failure.malformed }
        let fm = FileManager.default
        let staging = folder.deletingLastPathComponent().appendingPathComponent(".ipf-" + UUID().uuidString)
        try fm.createDirectory(at: staging, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: staging) }

        var fields = ExportFields()
        try fields.add(String(codePage))
        try fields.add(String(topics.count))
        try fields.add(title)
        for topic in topics {
            try fields.add("\(topic.level) \(topic.hidden ? 1 : 0)")
            try fields.add(topic.title)
        }
        try exportMetadata(&fields)
        var images = [Int: Bool]()
        for topic in topics {
            try fields.add("T")
            var automatic = [Int]()
            let parts = try blocks(topic) { automatic.append($0) }
            for target in automatic { try fields.add("A \(target+1)") }
            for block in parts {
                if let offset = block.image {
                    let first = images[offset] == nil
                    if first {
                        do {
                            let data = try bitmapFile(at: offset)
                            try data.write(to: staging.appendingPathComponent("image-\(offset).bmp"))
                            images[offset] = true
                        } catch is Failure {
                            images[offset] = false
                        }
                    }
                    try fields.add("M \(offset) \(images[offset] == true ? 1 : (first ? 0 : -1))")
                    continue
                }
                try fields.add("B \(block.fixed ? 1 : 0)")
                let raw = Array(block.text.utf8)
                var cursor = 0
                for link in block.links {
                    try fields.add(String(decoding: raw[cursor..<link.range.lowerBound], as: UTF8.self))
                    try fields.add("L \(link.target+1)")
                    try fields.add(String(decoding: raw[link.range], as: UTF8.self))
                    cursor = link.range.upperBound
                }
                try fields.add(String(decoding: raw[cursor...], as: UTF8.self))
            }
        }
        let project = try fields.render()
        guard let marker = project.range(of: Data("\n:euserdoc.\n".utf8), options: .backwards) else { throw Failure.malformed }
        let split = marker.upperBound
        let report = project[split...]
        try report.write(to: staging.appendingPathComponent("README.txt"))
        try project[..<split].write(to: staging.appendingPathComponent("book.ipf"))
        try fm.moveItem(at: staging, to: folder)
        return String(decoding: report, as: UTF8.self)
    }
}
