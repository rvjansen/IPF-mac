import Foundation

// Inspect source bytes independently of the portable renderer.
extension Book {
    // The packed OS/2 records are little-endian and frequently unaligned.
    struct Bytes {
        let data: Data
        func byte(_ p: Int) throws -> Int {
            guard data.indices.contains(p) else { throw Failure.malformed }
            return Int(data[p])
        }
        func word(_ p: Int) throws -> Int {
            try byte(p) | (byte(p+1) << 8)
        }
        func offset(_ p: Int) throws -> Int {
            try word(p) | (word(p+2) << 16)
        }
    }


    var rawRecords: UnsafeBufferPointer<Int64> {
        var count = 0
        let records = inf_records(handle, &count)
        return UnsafeBufferPointer(start: records, count: count)
    }

    var sourceEncoding: String.Encoding {
        if codePage == 0 || codePage == 65001 { return .utf8 }
        let cf = CFStringConvertWindowsCodepageToEncoding(UInt32(codePage))
        return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cf))
    }

    func snapshot(_ bytes: Bytes) -> ([String], [[Int]]) {
        let r = rawRecords
        var cursor = 7
        let words = (0..<Int(r[4])).map { _ -> String in
            defer { cursor += 2 }
            let data = bytes.data[Int(r[cursor])..<Int(r[cursor+1])].prefix { $0 != 0 }
            return String(data: data, encoding: sourceEncoding) ?? String(decoding: data, as: UTF8.self)
        }
        let cells = topics.map { _ -> [Int] in
            let count = Int(r[cursor+4])
            cursor += 5
            defer { cursor += count }
            return r[cursor..<(cursor+count)].map { Int($0) }
        }
        return (words, cells)
    }
}
