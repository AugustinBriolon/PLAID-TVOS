import Foundation

/// Reads, from a Matroska film's bytes as they stream past, the blocks of a few tracks: a subtitle track whose lines
/// the file's index does not list can only be found this way (ADR 0060). It reads the bytes the phone already
/// downloads to convert the film, so nothing more is downloaded. Bytes may start anywhere: it waits for a cluster.
public struct MatroskaBlockReader {
    public struct Block: Equatable, Sendable {
        public let track: UInt64
        /// In seconds from the start of the film.
        public let time: Double
        /// In seconds, when a BlockGroup says.
        public let duration: Double?
        /// The frame, as stored (compressed when the track says so).
        public let data: Data
    }

    private let tracks: Set<UInt64>
    private let seconds: Double
    private var pending = Data()
    /// Bytes still to drop: the rest of an element nobody wants.
    private var skipping = 0
    private var inCluster = false
    /// Bytes left in the cluster being read; nil when its size is not written.
    private var clusterLeft: Int?
    private var clusterTime: Int64?
    /// The film time the reader has passed: blocks before it have all been given.
    public private(set) var reached: Double?

    private static let cluster: [UInt8] = [0x1F, 0x43, 0xB6, 0x75]
    /// A subtitle group is a few bytes of text or a picture of some kilobytes; past this, it is a picture frame.
    private static let largestKept = 2_000_000

    /// - Parameter timecodeScale: nanoseconds per tick of the file's clock.
    public init(tracks: Set<UInt64>, timecodeScale: Double) {
        self.tracks = tracks
        seconds = timecodeScale / 1_000_000_000
    }

    /// The next bytes of the stream, in order; returns the wanted blocks they complete.
    public mutating func append(_ bytes: Data) -> [Block] {
        var bytes = bytes[...]
        if skipping > 0 {
            let dropped = min(skipping, bytes.count)
            skipping -= dropped
            bytes = bytes.dropFirst(dropped)
            consume(dropped)
        }
        pending.append(contentsOf: bytes)
        var blocks: [Block] = []
        while let block = step() {
            if let block { blocks.append(block) }
        }
        return blocks
    }

    /// One element: nil when more bytes are needed, `.some(nil)` when an element was read or skipped.
    private mutating func step() -> Block?? {
        guard skipping == 0 else { return nil }
        guard inCluster else { return findCluster() ? .some(nil) : nil }
        if clusterLeft == 0 { inCluster = false; return .some(nil) }
        guard let (id, size, header) = Self.elementHeader(pending) else { return nil }
        switch id {
        case 0x1F43_B675: // the next cluster, when this one's size was not written
            inCluster = false
            return .some(nil)
        case 0xE7: // Timecode
            guard let size, pending.count >= header + size else { return nil }
            clusterTime = Int64(EBML.unsigned([UInt8](pending), header..<(header + size)))
            drop(header + size)
            return .some(nil)
        case 0xA3, 0xA0: // SimpleBlock, BlockGroup
            guard let size else { return lose() }
            // The track is in the block's first byte: a SimpleBlock's, or the Block inside a group.
            let trackAt = id == 0xA3 ? header : Self.elementHeader(pending.dropFirst(header)).map { header + $0.2 }
            guard let trackAt, pending.count > trackAt else { return nil }
            let number = UInt64(pending[pending.startIndex + trackAt] & 0x7F)
            guard tracks.contains(number), size <= Self.largestKept else {
                passTime(id: id, header: header)
                skip(header + size)
                return .some(nil)
            }
            guard pending.count >= header + size else { return nil }
            let element = Data(pending.prefix(header + size))
            drop(header + size)
            let block = read(element, isGroup: id == 0xA0)
            if let block { reached = max(reached ?? 0, block.time) }
            return .some(block)
        default:
            guard let size else { return lose() }
            skip(header + size)
            return .some(nil)
        }
    }

    /// Notes how far the film has gone from a block of another track, read from its own header.
    private mutating func passTime(id: UInt32, header: Int) {
        let at = id == 0xA3 ? header : (Self.elementHeader(pending.dropFirst(header)).map { header + $0.2 } ?? header)
        guard pending.count >= at + 3, let clusterTime else { return }
        let relative = Int16(bitPattern: UInt16(pending[pending.startIndex + at + 1]) << 8 | UInt16(pending[pending.startIndex + at + 2]))
        reached = max(reached ?? 0, Double(clusterTime + Int64(relative)) * seconds)
    }

    private func read(_ element: Data, isGroup: Bool) -> Block? {
        let bytes = [UInt8](element)
        guard let outer = EBML.children(of: bytes, in: 0..<bytes.count).first, let clusterTime else { return nil }
        var block = outer
        var duration: Double?
        if isGroup {
            let fields = EBML.children(of: bytes, in: outer.payload)
            guard let inner = fields.first(where: { $0.id == 0xA1 }) else { return nil }
            block = inner
            duration = fields.first { $0.id == 0x9B }.map { Double(EBML.unsigned(bytes, $0.payload)) * seconds }
        }
        let payload = block.payload
        guard payload.count > 4 else { return nil }
        let relative = Int16(bitPattern: UInt16(bytes[payload.lowerBound + 1]) << 8 | UInt16(bytes[payload.lowerBound + 2]))
        return Block(track: UInt64(bytes[payload.lowerBound] & 0x7F), time: Double(clusterTime + Int64(relative)) * seconds,
                     duration: duration, data: Data(bytes[(payload.lowerBound + 4)..<payload.upperBound]))
    }

    /// Looks for a cluster: its id, a size, then one of its first elements. Keeps the last bytes, which may open one.
    private mutating func findCluster() -> Bool {
        var from = pending.startIndex
        while let found = pending[from...].firstRange(of: Self.cluster) {
            let start = found.lowerBound - pending.startIndex
            guard let (_, size, header) = Self.elementHeader(pending.dropFirst(start)) else { break }
            guard let child = Self.elementHeader(pending.dropFirst(start + header)) else { break }
            // A cluster opens with its Timecode, or a CRC-32 (ffmpeg writes one), its Position or PrevSize.
            if [0xE7, 0xBF, 0xA7, 0xAB].contains(child.0) {
                drop(start + header)
                inCluster = true
                clusterLeft = size
                clusterTime = nil
                return true
            }
            from = found.upperBound
        }
        let keep = min(pending.count, 3 + 12)
        drop(pending.count - keep)
        return false
    }

    /// An element whose size is not written, other than a cluster: the reader waits for the next cluster.
    private mutating func lose() -> Block?? {
        inCluster = false
        drop(1)
        return .some(nil)
    }

    private mutating func skip(_ count: Int) {
        let dropped = min(count, pending.count)
        drop(dropped)
        skipping = count - dropped
    }

    private mutating func drop(_ count: Int) {
        pending = Data(pending.dropFirst(count))
        consume(count)
    }

    /// Counts what the cluster has left; bytes outside one count for nothing.
    private mutating func consume(_ count: Int) {
        guard inCluster, let left = clusterLeft else { return }
        clusterLeft = max(left - count, 0)
    }

    /// An element's id, size (nil when not written) and header length, from its first bytes.
    static func elementHeader(_ data: Data) -> (UInt32, Int?, Int)? {
        let bytes = [UInt8](data.prefix(12))
        guard let first = bytes.first, first != 0 else { return nil }
        let idLength = first.leadingZeroBitCount + 1
        guard idLength <= 4, bytes.count > idLength else { return nil }
        let id = bytes[0..<idLength].reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
        let sizeFirst = bytes[idLength]
        guard sizeFirst != 0 else { return nil }
        let sizeLength = sizeFirst.leadingZeroBitCount + 1
        guard bytes.count >= idLength + sizeLength else { return nil }
        var size = UInt64(sizeFirst & (0xFF >> sizeLength))
        var allOnes = size == UInt64(0xFF >> sizeLength)
        for byte in bytes[(idLength + 1)..<(idLength + sizeLength)] {
            size = size << 8 | UInt64(byte)
            allOnes = allOnes && byte == 0xFF
        }
        return (id, allOnes || size > UInt64(Int32.max) * 512 ? nil : Int(size), idLength + sizeLength)
    }
}
