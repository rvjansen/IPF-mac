import Foundation
import CoreGraphics

extension Book {
    // OS/2 core bitmaps use a three-byte BGR palette and bottom-up scanlines.
    private func raster(at offset: Int) throws -> (Int, Int, Int, Int, Int, [UInt8]) {
        let start = try bytes.offset(78) + offset
        guard try bytes.word(start) == 0x4d62, try bytes.offset(start+14) == 12,
              try bytes.word(start+22) == 1 else { throw Failure.malformed }
        let width = try bytes.word(start+18), height = try bytes.word(start+20)
        let depth = try bytes.word(start+24)
        guard width > 0, height > 0, width * height <= 16_777_216,
              [1,4,8,24].contains(depth) else { throw Failure.malformed }
        let stride = ((width * depth + 31) / 32) * 4
        let expected = stride * height
        let palette = start + 26
        let header = palette + (depth <= 8 ? 3 << depth : 0)
        let end = try header + 4 + bytes.offset(header)
        let blockSize = try bytes.word(header+4)
        guard blockSize > 0, end <= bytes.data.count else { throw Failure.malformed }
        var p = header + 6
        var pixels = [UInt8]()
        pixels.reserveCapacity(expected)
        while p < end && pixels.count < expected {
            let next = try p + 2 + bytes.word(p)
            guard next > p+3, next <= end else { throw Failure.malformed }
            let input = bytes.data[(p+3)..<next]
            let limit = min(blockSize, expected - pixels.count)
            switch try bytes.byte(p+2) {
            case 0:
                guard input.count <= limit else { throw Failure.malformed }
                pixels.append(contentsOf: input)
            case 2:
                let expanded = try Self.expand(input, limit: limit)
                pixels.append(contentsOf: expanded)
                pixels.append(contentsOf: repeatElement(0, count: limit - expanded.count))
            default: throw Failure.malformed
            }
            p = next
        }
        guard pixels.count == expected else { throw Failure.malformed }
        return (width, height, depth, stride, palette, pixels)
    }

    func bitmapFile(at offset: Int) throws -> Data {
        let (_, _, depth, _, palette, pixels) = try raster(at: offset)
        let end = palette + (depth <= 8 ? 3 << depth : 0)
        var file = Data(bytes.data[(palette - 26)..<end])
        file[0] = 0x42
        // Some INF producers leave Windows header sizes in OS/2 core bitmaps.
        for (position, value) in [(2, file.count + pixels.count), (10, file.count)] {
            var n = UInt32(value).littleEndian
            withUnsafeBytes(of: &n) { file.replaceSubrange(position..<position+4, with: $0) }
        }
        file.append(contentsOf: pixels)
        return file
    }

    func bitmap(at offset: Int) throws -> CGImage {
        let (width, height, depth, stride, palette, pixels) = try raster(at: offset)
        var rgba = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            let row = (height - 1 - y) * stride
            for x in 0..<width {
                let src = row + x * depth / 8
                let dest = (y * width + x) * 4
                if depth == 24 {
                    for c in 0..<3 { rgba[dest+c] = pixels[src+2-c] }
                } else {
                    let shift = 8 - depth - (x * depth % 8)
                    let entry = Int(pixels[src]) >> shift & ((1 << depth) - 1)
                    for c in 0..<3 { rgba[dest+c] = bytes.data[palette + entry * 3 + 2 - c] }
                }
            }
        }
        guard let provider = CGDataProvider(data: Data(rgba) as CFData),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8,
                bitsPerPixel: 32, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        else { throw Failure.malformed }
        return image
    }

    // MSB-first LZW. Dictionary entries refer to slices of the decoded block.
    private static func expand(_ data: Data, limit: Int) throws -> [UInt8] {
        var table = [Range<Int>](repeating: 0..<0, count: 4096)
        var output = [UInt8]()
        output.reserveCapacity(limit)
        var bit = 0, width = 9, next = 258
        var previous: Int?
        while bit < data.count * 8 && output.count < limit {
            var code = 0
            for _ in 0..<width {
                code <<= 1
                if bit < data.count * 8 {
                    code |= Int(data[data.startIndex + bit / 8] >> (7 - bit % 8)) & 1
                }
                bit += 1
            }
            if code == 257 { break }
            if code == 256 {
                next = 258
                width = 9
                previous = nil
                continue
            }
            let start = output.count
            if code < 256 {
                output.append(UInt8(code))
            } else if code < next {
                for i in table[code] { output.append(output[i]) }
            } else if code == next, let previous {
                for i in previous..<start { output.append(output[i]) }
                output.append(output[previous])
            } else { throw Failure.malformed }
            guard output.count <= limit else { throw Failure.malformed }
            if let previous, next < table.count {
                table[next] = previous..<(start+1)
                next += 1
                if next == (1 << width) - 1 && width < 12 { width += 1 }
            }
            previous = start
        }
        return output
    }
}
