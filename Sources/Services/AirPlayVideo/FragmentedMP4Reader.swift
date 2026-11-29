import Foundation

/// Reads, as it arrives, the fragmented MP4 that libVLC writes for AirPlay video: the header an Apple player needs
/// first, then each fragment with what a segmenter must know about it. libVLC writes one fragment per frame.
public struct FragmentedMP4Reader {
    public struct Fragment: Equatable, Sendable {
        /// The `moof` box and its `mdat`.
        public let data: Data
        /// Decode time of the fragment's first video frame, in seconds; nil for a fragment that only carries sound.
        public let videoTime: Double?
        public let startsWithKeyframe: Bool
    }

    public enum Piece: Equatable, Sendable {
        /// `ftyp` and `moov`, sent once before the first fragment.
        case header(Data)
        case fragment(Fragment)
    }

    public struct MalformedStream: Error {}

    private struct PendingFragment {
        var data: Data
        var videoTime: Double?
        var startsWithKeyframe = false
    }

    private var unread = Data()
    private var header = Data()
    private var headerSent = false
    private var video: (track: UInt32, timescale: Double)?
    private var timescales: [UInt32: Double] = [:]
    private var pending: PendingFragment?
    private let timeOffset: Double

    /// - Parameter timeOffset: seconds added to every timestamp. A conversion started mid-film counts from zero;
    ///   with where it started, its fragments carry the film's own clock, as a whole-film playlist needs.
    public init(timeOffset: Double = 0) {
        self.timeOffset = timeOffset
    }

    /// Takes the next bytes of the stream, cut anywhere, and returns what they complete.
    public mutating func append(_ bytes: Data) throws -> [Piece] {
        unread.append(bytes)
        var pieces: [Piece] = []
        while let box = try nextBox() {
            if let piece = take(box) { pieces.append(piece) }
        }
        return pieces
    }

    private mutating func nextBox() throws -> MP4Box? {
        guard let size = unread.uint32(at: 0), let type = unread.fourCC(at: 4) else { return nil }
        var length = Int(size)
        var headerLength = 8
        if size == 1 {
            guard let large = unread.uint64(at: 8) else { return nil }
            guard large <= UInt64(Int32.max) * 64 else { throw MalformedStream() }
            (length, headerLength) = (Int(large), 16)
        }
        guard length >= headerLength else { throw MalformedStream() }
        guard unread.count >= length else { return nil }
        let data = Data(unread.prefix(length))
        unread = Data(unread.dropFirst(length))
        return MP4Box(type: type, data: data, headerLength: headerLength)
    }

    private mutating func take(_ box: MP4Box) -> Piece? {
        switch box.type {
        case "moof":
            pending = fragment(from: box)
            guard !headerSent else { return nil }
            headerSent = true
            return .header(Self.retaggedForApple(header))
        case "mdat":
            guard var fragment = pending else { return nil }
            pending = nil
            fragment.data.append(box.data)
            return .fragment(Fragment(data: fragment.data, videoTime: fragment.videoTime,
                                      startsWithKeyframe: fragment.startsWithKeyframe))
        default:
            guard !headerSent else { return nil }
            header.append(box.data)
            if box.type == "moov" { (video, timescales) = (Self.videoTrack(in: box), Self.timescales(in: box)) }
            return nil
        }
    }

    /// Apple's players only take HEVC whose sample entry is `hvc1`; libVLC writes `hev1` for the same bytes
    /// (the parameter sets are in the header either way). The header is a few kilobytes of metadata.
    static func retaggedForApple(_ header: Data) -> Data {
        var header = header
        let (from, to) = (Data("hev1".utf8), Data("hvc1".utf8))
        while let range = header.range(of: from) { header.replaceSubrange(range, with: to) }
        return header
    }

    private static func videoTrack(in moov: MP4Box) -> (track: UInt32, timescale: Double)? {
        for trak in moov.children where trak.type == "trak" {
            guard let media = trak.child("mdia"), media.child("hdlr")?.payload.fourCC(at: 8) == "vide",
                  let trackHeader = trak.child("tkhd")?.payload, let mediaHeader = media.child("mdhd")?.payload,
                  let track = trackHeader.uint32(at: trackHeader.first == 1 ? 20 : 12),
                  let timescale = mediaHeader.uint32(at: mediaHeader.first == 1 ? 20 : 12), timescale > 0
            else { continue }
            return (track, Double(timescale))
        }
        return nil
    }

    private static func timescales(in moov: MP4Box) -> [UInt32: Double] {
        var timescales: [UInt32: Double] = [:]
        for trak in moov.children where trak.type == "trak" {
            guard let trackHeader = trak.child("tkhd")?.payload, let mediaHeader = trak.child("mdia")?.child("mdhd")?.payload,
                  let track = trackHeader.uint32(at: trackHeader.first == 1 ? 20 : 12),
                  let timescale = mediaHeader.uint32(at: mediaHeader.first == 1 ? 20 : 12) else { continue }
            timescales[track] = Double(timescale)
        }
        return timescales
    }

    /// The `moof` with `timeOffset` added to each track's decode time (64-bit ones, the only kind libVLC writes).
    private func shifted(_ moof: MP4Box) -> Data {
        guard timeOffset != 0 else { return moof.data }
        var data = moof.data
        for traf in MP4Box.ranges(in: data, moof.headerLength..<data.count) where traf.type == "traf" {
            let boxes = MP4Box.ranges(in: data, (traf.range.lowerBound + 8)..<traf.range.upperBound)
            guard let trackHeader = boxes.first(where: { $0.type == "tfhd" }), let time = boxes.first(where: { $0.type == "tfdt" }),
                  let track = Data(data[trackHeader.range]).uint32(at: 12), let timescale = timescales[track],
                  data[time.range.lowerBound + 8] == 1, let old = Data(data[time.range]).uint64(at: 12) else { continue }
            let new = old + UInt64((timeOffset * timescale).rounded())
            data.replaceSubrange((time.range.lowerBound + 12)..<(time.range.lowerBound + 20), with: withUnsafeBytes(of: new.bigEndian) { Data($0) })
        }
        return data
    }

    private func fragment(from moof: MP4Box) -> PendingFragment {
        var fragment = PendingFragment(data: shifted(moof))
        guard let video else { return fragment }
        for traf in moof.children where traf.type == "traf" {
            guard let trackHeader = traf.child("tfhd")?.payload, trackHeader.uint32(at: 4) == video.track,
                  let time = Self.decodeTime(traf.child("tfdt")?.payload) else { continue }
            fragment.videoTime = Double(time) / video.timescale + timeOffset
            let flags = Self.firstSampleFlags(run: traf.child("trun")?.payload, trackHeader: trackHeader)
            fragment.startsWithKeyframe = flags & Self.nonSyncSample == 0
        }
        return fragment
    }

    private static let nonSyncSample: UInt32 = 0x0001_0000

    private static func decodeTime(_ box: Data?) -> UInt64? {
        guard let box else { return nil }
        return box.first == 1 ? box.uint64(at: 4) : box.uint32(at: 4).map(UInt64.init)
    }

    /// The flags of the fragment's first sample: the run's own, else its per-sample ones, else the track's default.
    /// shortcut: the movie-wide default (`trex`) is not read, libVLC always writes a default per fragment; read it
    /// if another muxer feeds this.
    private static func firstSampleFlags(run: Data?, trackHeader: Data) -> UInt32 {
        if let run, let runFlags = run.uint32(at: 0) {
            let afterOffset = 8 + (runFlags & 0x1 != 0 ? 4 : 0)
            if runFlags & 0x4 != 0, let flags = run.uint32(at: afterOffset) { return flags }
            let afterSize = afterOffset + (runFlags & 0x100 != 0 ? 4 : 0) + (runFlags & 0x200 != 0 ? 4 : 0)
            if runFlags & 0x400 != 0, let flags = run.uint32(at: afterSize) { return flags }
        }
        guard let headerFlags = trackHeader.uint32(at: 0), headerFlags & 0x20 != 0 else { return 0 }
        var offset = 8
        for (bit, size) in [(UInt32(0x1), 8), (0x2, 4), (0x8, 4), (0x10, 4)] where headerFlags & bit != 0 { offset += size }
        return trackHeader.uint32(at: offset) ?? 0
    }
}

/// One MP4 box: its four-letter type and its bytes, header included.
struct MP4Box {
    let type: String
    let data: Data
    let headerLength: Int

    var payload: Data { Data(data.dropFirst(headerLength)) }

    /// The boxes inside this one; stops at the first size that does not fit.
    var children: [MP4Box] {
        var boxes: [MP4Box] = []
        var rest = payload
        while let size = rest.uint32(at: 0), let type = rest.fourCC(at: 4), size >= 8, Int(size) <= rest.count {
            boxes.append(MP4Box(type: type, data: Data(rest.prefix(Int(size))), headerLength: 8))
            rest = Data(rest.dropFirst(Int(size)))
        }
        return boxes
    }

    func child(_ type: String) -> MP4Box? { children.first { $0.type == type } }

    /// Where the boxes of `range` sit in `data` (indexed from zero), for editing them in place.
    static func ranges(in data: Data, _ range: Range<Int>) -> [(type: String, range: Range<Int>)] {
        var boxes: [(type: String, range: Range<Int>)] = []
        var offset = range.lowerBound
        let bytes = Data(data)
        while let size = bytes.uint32(at: offset), let type = bytes.fourCC(at: offset + 4), size >= 8, offset + Int(size) <= range.upperBound {
            boxes.append((type, offset..<(offset + Int(size))))
            offset += Int(size)
        }
        return boxes
    }
}

extension Data {
    /// Big-endian reads from the start of the data; nil when the bytes are not there yet.
    func uint32(at offset: Int) -> UInt32? {
        guard offset >= 0, count >= offset + 4 else { return nil }
        return dropFirst(offset).prefix(4).reduce(0) { $0 << 8 | UInt32($1) }
    }

    func uint64(at offset: Int) -> UInt64? {
        guard offset >= 0, count >= offset + 8 else { return nil }
        return dropFirst(offset).prefix(8).reduce(0) { $0 << 8 | UInt64($1) }
    }

    func fourCC(at offset: Int) -> String? {
        guard offset >= 0, count >= offset + 4 else { return nil }
        return String(bytes: dropFirst(offset).prefix(4), encoding: .isoLatin1)
    }
}
