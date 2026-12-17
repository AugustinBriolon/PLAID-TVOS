import Foundation

/// A Blu-ray subtitle (PGS, `S_HDMV/PGS` in Matroska) as a picture to read: what one block puts on screen, dark
/// letters on white so text recognition reads it as print. An empty one takes the previous line off the screen.
/// Only what a subtitle needs is read: the palette, the objects and where the composition places them.
public struct PGSPicture: Equatable, Sendable {
    public struct Object: Equatable, Sendable {
        public let x: Int
        public let y: Int
        public let width: Int
        public let height: Int
        /// One byte a pixel, row by row: 0 is ink, 255 is paper.
        public let gray: [UInt8]
    }

    /// Top to bottom, as they are on screen.
    public let objects: [Object]
    public var isEmpty: Bool { objects.isEmpty }

    private enum Segment: UInt8 {
        case palette = 0x14, object = 0x15, composition = 0x16, window = 0x17, end = 0x80
    }

    /// Reads one display set: a Matroska PGS block holds its segments, each a type byte, a two-byte length, the data.
    /// Nil when it is not a display set this can read.
    public init?(block: Data) {
        let bytes = [UInt8](block)
        var palette: [UInt8: (luma: UInt8, alpha: UInt8)] = [:]
        var placed: [(id: UInt16, x: Int, y: Int)] = []
        var coded: [UInt16: (width: Int, height: Int, data: [UInt8])] = [:]
        var hasComposition = false
        var at = 0
        while at + 3 <= bytes.count {
            let type = bytes[at]
            let length = Int(bytes[at + 1]) << 8 | Int(bytes[at + 2])
            let start = at + 3
            guard start + length <= bytes.count else { return nil }
            let data = Array(bytes[start..<(start + length)])
            at = start + length
            switch Segment(rawValue: type) {
            case .composition:
                guard data.count >= 11 else { return nil }
                hasComposition = true
                var offset = 11
                for _ in 0..<Int(data[10]) {
                    guard offset + 8 <= data.count else { return nil }
                    let id = UInt16(data[offset]) << 8 | UInt16(data[offset + 1])
                    let cropped = data[offset + 3] & 0x80 != 0
                    placed.append((id, Int(data[offset + 4]) << 8 | Int(data[offset + 5]), Int(data[offset + 6]) << 8 | Int(data[offset + 7])))
                    offset += cropped ? 16 : 8
                }
            case .palette:
                for entry in stride(from: 2, to: data.count - 4, by: 5) {
                    // Index, Y, Cr, Cb, alpha: the letters' shape is in luma and alpha.
                    palette[data[entry]] = (data[entry + 1], data[entry + 4])
                }
            case .object:
                guard data.count >= 4 else { return nil }
                let id = UInt16(data[0]) << 8 | UInt16(data[1])
                // Sequence flag 0x80: the first part, which gives the size; later parts add to its picture.
                if data[3] & 0x80 != 0 {
                    guard data.count >= 11 else { return nil }
                    coded[id] = (Int(data[7]) << 8 | Int(data[8]), Int(data[9]) << 8 | Int(data[10]), Array(data[11...]))
                } else if var known = coded[id] {
                    known.data += data[4...]
                    coded[id] = known
                }
            case .window, .end, nil:
                break
            }
        }
        guard hasComposition else { return nil }
        objects = placed.compactMap { place in
            coded[place.id].flatMap { Self.decode($0.data, width: $0.width, height: $0.height, palette: palette) }
                .map { Object(x: place.x, y: place.y, width: $0.width, height: $0.height, gray: $0.gray) }
        }.sorted { $0.y < $1.y }
    }

    /// The run-length coded pixels, as ink on paper: a pixel's darkness is its luma times its alpha.
    private static func decode(_ data: [UInt8], width: Int, height: Int, palette: [UInt8: (luma: UInt8, alpha: UInt8)])
        -> (width: Int, height: Int, gray: [UInt8])? {
        guard width > 0, height > 0, width * height <= 4_000_000 else { return nil }
        var gray = [UInt8](repeating: 255, count: width * height)
        var x = 0, y = 0, at = 0
        func put(_ color: UInt8, _ count: Int) {
            guard let entry = palette[color], entry.alpha > 0 else { x += count; return }
            let ink = UInt8(255 - Int(entry.luma) * Int(entry.alpha) / 255)
            for _ in 0..<count where x < width && y < height {
                gray[y * width + x] = ink
                x += 1
            }
        }
        while at < data.count, y < height {
            let first = data[at]; at += 1
            if first != 0 { put(first, 1); continue }
            guard at < data.count else { break }
            let flags = data[at]; at += 1
            if flags == 0 { x = 0; y += 1; continue }
            var count = Int(flags & 0x3F)
            if flags & 0x40 != 0 { guard at < data.count else { break }; count = count << 8 | Int(data[at]); at += 1 }
            var color: UInt8 = 0
            if flags & 0x80 != 0 { guard at < data.count else { break }; color = data[at]; at += 1 }
            put(color, count)
        }
        return (width, height, gray)
    }
}
