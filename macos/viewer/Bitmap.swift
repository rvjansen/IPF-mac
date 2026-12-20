import Foundation
import ImageIO

extension Book {
    func bitmapFile(at offset: Int) throws -> Data {
        var count = 0
        guard let handle, let value = UInt32(exactly: offset), let bytes = inf_bitmap(handle, value, &count) else {
            throw Failure.malformed
        }
        return Data(bytesNoCopy: bytes, count: count, deallocator: .free)
    }

    func bitmap(at offset: Int) throws -> CGImage {
        let data = try bitmapFile(at: offset)
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw Failure.malformed }
        return image
    }
}
