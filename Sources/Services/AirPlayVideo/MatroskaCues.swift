import Foundation

/// What AirPlay video needs to know of a Matroska film before converting any of it: how long it is and where its
/// keyframes are, so the TV gets the whole film's playlist at once (a growing one shows as « live » from 0:00 and
/// made a Samsung TV unstable).
public struct MatroskaHead: Equatable, Sendable {
    /// File offset of the Segment's content: the positions of its seek table count from there.
    public var segmentStart = 0
    /// Nanoseconds per tick of the file's clock.
    public var timecodeScale = 1_000_000.0
    /// In seconds.
    public var duration: Double?
    public var videoTrack: UInt64?
    /// Seconds between two frames of the video track, when the file says.
    public var frameDuration: Double?
    /// The video track's transfer characteristics, when the file says (ISO 23001-8: 16 is PQ, 18 is HLG).
    public var videoTransfer: UInt64?
    /// File offsets of the top-level elements the seek table lists, by element id.
    public var positions: [UInt32: Int] = [:]
    /// The subtitle tracks, in the file's order (`MatroskaSubtitles`).
    public var subtitleTracks: [MatroskaSubtitleTrack] = []
}

public enum Matroska {
    public static let info: UInt32 = 0x1549_A966
    public static let tracks: UInt32 = 0x1654_AE6B
    public static let cues: UInt32 = 0x1C53_BB6B
    private static let segment: UInt32 = 0x1853_8067
    private static let seekHead: UInt32 = 0x114D_9B74
    static let cluster: UInt32 = 0x1F43_B675

    /// Reads the start of a file: the seek table, and the film's info and tracks when they sit before the pictures.
    /// Nil when it is not a Matroska file.
    public static func head(_ start: Data) -> MatroskaHead? {
        let bytes = [UInt8](start)
        guard let segment = EBML.children(of: bytes, in: 0..<bytes.count).first(where: { $0.id == segment }) else { return nil }
        var head = MatroskaHead()
        head.segmentStart = segment.payload.lowerBound
        for element in EBML.children(of: bytes, in: segment.payload) {
            if element.id == cluster { break }
            guard element.isComplete else { continue }
            if element.id == seekHead { readSeekTable(bytes, element.payload, into: &head) }
            read(element, bytes, into: &head)
        }
        return head
    }

    /// Reads an Info or Tracks element fetched on its own, when the start of the file did not hold it.
    public static func read(_ element: Data, into head: inout MatroskaHead) {
        let bytes = [UInt8](element)
        guard let element = EBML.children(of: bytes, in: 0..<bytes.count).first, element.isComplete else { return }
        read(element, bytes, into: &head)
    }

    /// The length of the element these first bytes open, header included; nil when its size is not written.
    public static func elementLength(_ header: Data) -> Int? {
        let bytes = [UInt8](header)
        guard let element = EBML.children(of: bytes, in: 0..<bytes.count).first, let size = element.size else { return nil }
        return element.payload.lowerBound + size
    }

    /// The times, in seconds, of the video keyframes the Cues element lists.
    public static func keyframes(cues: Data, head: MatroskaHead) -> [Double] {
        let bytes = [UInt8](cues)
        guard let cues = EBML.children(of: bytes, in: 0..<bytes.count).first(where: { $0.id == Self.cues }) else { return [] }
        var times: [Double] = []
        for point in EBML.children(of: bytes, in: cues.payload) where point.id == 0xBB && point.isComplete {
            let fields = EBML.children(of: bytes, in: point.payload)
            guard let time = fields.first(where: { $0.id == 0xB3 }) else { continue }
            let tracks = fields.filter { $0.id == 0xB7 }.compactMap { position in
                EBML.children(of: bytes, in: position.payload).first { $0.id == 0xF7 }.map { EBML.unsigned(bytes, $0.payload) }
            }
            guard head.videoTrack == nil || tracks.contains(head.videoTrack ?? 0) else { continue }
            times.append(Double(EBML.unsigned(bytes, time.payload)) * head.timecodeScale / 1_000_000_000)
        }
        return times
    }

    private static func read(_ element: EBMLElement, _ bytes: [UInt8], into head: inout MatroskaHead) {
        switch element.id {
        case info: readInfo(bytes, element.payload, into: &head)
        case tracks: readTracks(bytes, element.payload, into: &head)
        default: break
        }
    }

    private static func readSeekTable(_ bytes: [UInt8], _ range: Range<Int>, into head: inout MatroskaHead) {
        for seek in EBML.children(of: bytes, in: range) where seek.id == 0x4DBB {
            let fields = EBML.children(of: bytes, in: seek.payload)
            guard let id = fields.first(where: { $0.id == 0x53AB }), let position = fields.first(where: { $0.id == 0x53AC }) else { continue }
            head.positions[UInt32(truncatingIfNeeded: EBML.unsigned(bytes, id.payload))] = head.segmentStart + Int(EBML.unsigned(bytes, position.payload))
        }
    }

    private static func readInfo(_ bytes: [UInt8], _ range: Range<Int>, into head: inout MatroskaHead) {
        let fields = EBML.children(of: bytes, in: range)
        if let scale = fields.first(where: { $0.id == 0x2A_D7B1 }) { head.timecodeScale = Double(EBML.unsigned(bytes, scale.payload)) }
        if let duration = fields.first(where: { $0.id == 0x4489 }) {
            head.duration = EBML.float(bytes, duration.payload) * head.timecodeScale / 1_000_000_000
        }
    }

    private static func readTracks(_ bytes: [UInt8], _ range: Range<Int>, into head: inout MatroskaHead) {
        head.subtitleTracks = []
        var hasVideo = false
        for (index, entry) in EBML.children(of: bytes, in: range).filter({ $0.id == 0xAE }).enumerated() {
            let fields = EBML.children(of: bytes, in: entry.payload)
            guard let type = fields.first(where: { $0.id == 0x83 }), let number = fields.first(where: { $0.id == 0xD7 }) else { continue }
            switch EBML.unsigned(bytes, type.payload) {
            case 1 where !hasVideo:
                hasVideo = true
                head.videoTrack = EBML.unsigned(bytes, number.payload)
                if let duration = fields.first(where: { $0.id == 0x23_E383 }) {
                    head.frameDuration = Double(EBML.unsigned(bytes, duration.payload)) / 1_000_000_000
                }
                // 0xE0: Video, 0x55B0: Colour, 0x55BA: TransferCharacteristics.
                head.videoTransfer = [0xE0, 0x55B0, 0x55BA].reduce(Optional(entry.payload)) { range, id in
                    range.flatMap { range in EBML.children(of: bytes, in: range).first { $0.id == id }?.payload }
                }.map { EBML.unsigned(bytes, $0) }
            case 0x11:
                head.subtitleTracks.append(subtitleTrack(bytes, fields, number: EBML.unsigned(bytes, number.payload), index: index))
            default: break
            }
        }
    }
}

/// One element of an EBML file (Matroska's container format): its id and where its content sits in the bytes read.
struct EBMLElement {
    let id: UInt32
    /// Clipped to the bytes at hand.
    let payload: Range<Int>
    /// Nil when the file does not say (a Segment written live).
    let size: Int?
    /// All of its content is in the bytes at hand.
    let isComplete: Bool
}

enum EBML {
    /// The elements in `range`, in order; stops where the bytes run out.
    static func children(of bytes: [UInt8], in range: Range<Int>) -> [EBMLElement] {
        var elements: [EBMLElement] = []
        var offset = range.lowerBound
        while offset < range.upperBound, let id = number(bytes, at: offset, limit: range.upperBound, keepsMarker: true), id.length <= 4,
              let size = number(bytes, at: offset + id.length, limit: range.upperBound, keepsMarker: false) {
            let start = offset + id.length + size.length
            let isUnknown = size.value == (UInt64(1) << (7 * UInt64(size.length))) - 1
            let length = isUnknown || size.value > UInt64(Int32.max) * 512 ? nil : Int(size.value)
            let end = min(start + (length ?? Int.max - start), range.upperBound)
            elements.append(EBMLElement(id: UInt32(id.value), payload: start..<end, size: length,
                                        isComplete: length.map { start + $0 <= range.upperBound } ?? false))
            offset = end
        }
        return elements
    }

    static func unsigned(_ bytes: [UInt8], _ range: Range<Int>) -> UInt64 {
        bytes[range].suffix(8).reduce(0) { $0 << 8 | UInt64($1) }
    }

    static func float(_ bytes: [UInt8], _ range: Range<Int>) -> Double {
        range.count == 4 ? Double(Float(bitPattern: UInt32(unsigned(bytes, range)))) : Double(bitPattern: unsigned(bytes, range))
    }

    /// A variable-length number: the count of leading zero bits of its first byte says how many bytes follow.
    private static func number(_ bytes: [UInt8], at offset: Int, limit: Int, keepsMarker: Bool) -> (value: UInt64, length: Int)? {
        guard offset < limit, bytes[offset] != 0 else { return nil }
        let length = bytes[offset].leadingZeroBitCount + 1
        guard offset + length <= limit else { return nil }
        let first = keepsMarker ? UInt64(bytes[offset]) : UInt64(bytes[offset] & (0xFF >> length))
        return (bytes[(offset + 1)..<(offset + length)].reduce(first) { $0 << 8 | UInt64($1) }, length)
    }
}
