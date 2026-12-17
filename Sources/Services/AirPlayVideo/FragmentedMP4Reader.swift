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
        /// The `moof` box's header length, to find its children when its `mdat` arrives.
        var headerLength = 8
    }

    private var unread = Data()
    private var header = Data()
    private var headerSent = false
    private var video: (track: UInt32, timescale: Double)?
    private var timescales: [UInt32: Double] = [:]
    private var pending: PendingFragment?
    private let anchor: Anchor?
    private var videoFragmentsSeen = 0
    /// libVLC's clock where the anchor should be, once its second frame tells where it started.
    private var expectedAnchor: Double?
    /// Seconds added to every track, known once the anchor keyframe arrives.
    private var commonOffset: Double?

    /// A keyframe whose film time is known (the file lists it): the stream is moved so that it lands there.
    public struct Anchor: Equatable, Sendable {
        public var time: Double
        /// The listed keyframe libVLC was asked to start from, before `time`. After a seek libVLC writes the first
        /// frame and the first sound at zero and the rest on its own clock (film time for a streamed film, time since
        /// the seek for a local one): the conversion starts one listed keyframe early, the anchor is found by its
        /// distance from there (files also hold keyframes their index does not list), and everything before it goes.
        public var startedAt: Double?

        public init(time: Double, startedAt: Double? = nil) {
            (self.time, self.startedAt) = (time, startedAt)
        }
    }

    /// Seconds between two frames, when known: the picture's decode times are rewritten on this beat.
    private let frameDuration: Double?
    /// The next picture's decode time, in its track's ticks.
    private var nextDecodeTime: Double?
    /// Presentation times rebuilt from the pictures' own display order.
    private var pictureOrder: (any PictureOrder)?
    /// Ticks added to every presentation time so that the anchor keyframe shows when the file says, known with it.
    private var presentationShift: Double?
    /// A picture's presentation time (ticks) and display order that the next ones are placed from: the first
    /// keyframe (its time is the anchor's), then each IDR picture, which restarts the count.
    private var orderBase: (time: Double, order: Int)?
    /// Frames between the first picture's decode time and its presentation, so that none is shown before it is decoded.
    private var decodeLead = 2
    /// An HEVC keyframe mid-film is followed by pictures shown before it: up to 8 (x265's most B-frames), and a margin.
    private static let openGroupLead = 10
    /// The latest presentation time placed, in ticks: an IDR picture comes one frame after it.
    private var latestPresentation: Double?
    /// How much the display order grows per frame, and the previous picture's order, which tells it.
    private var orderStep = 2
    private var previousOrder: Int?

    /// - Parameters:
    ///   - anchor: nil keeps libVLC's clock.
    ///   - frameDuration: the film's frame duration. libVLC writes the picture's decode times unevenly, some twice
    ///     and some zero frames long, when the film has reordered frames; the presentation times stay, and the
    ///     decode times are rewritten one frame apart, as a decoder expects them.
    ///   - soundDelay: seconds libVLC moved the sound early to make up for the phone's sound output latency (an
    ///     AirPlay route reports 2 s, libVLC takes 1 s of it), even when it only converts: they are added back.
    public init(anchor: Anchor? = nil, frameDuration: Double? = nil, soundDelay: Double = 0) {
        self.anchor = anchor
        self.frameDuration = frameDuration
        self.soundDelay = soundDelay
    }

    private let soundDelay: Double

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
            fragment.data = retimed(fragment.data, headerLength: fragment.headerLength, samples: box.payload)
            fragment.data.append(box.data)
            return .fragment(Fragment(data: fragment.data, videoTime: fragment.videoTime,
                                      startsWithKeyframe: fragment.startsWithKeyframe))
        default:
            guard !headerSent else { return nil }
            header.append(box.data)
            if box.type == "moov" {
                (video, timescales) = (Self.videoTrack(in: box), Self.timescales(in: box))
                if let payload = Self.configuration("avcC", in: box.data) { pictureOrder = H264PictureOrder(avcC: payload) }
                if let payload = Self.configuration("hvcC", in: box.data) {
                    pictureOrder = HEVCPictureOrder(hvcC: payload)
                    orderStep = 1 // HEVC counts pictures, H.264 fields
                    if let anchor, anchor.time > 1 { decodeLead = Self.openGroupLead }
                }
            }
            return nil
        }
    }

    /// The payload of the picture's decoder configuration box.
    private static func configuration(_ type: String, in moov: Data) -> Data? {
        guard let start = moov.range(of: Data(type.utf8)), let size = moov.uint32(at: start.lowerBound - moov.startIndex - 4) else { return nil }
        return Data(moov[start.upperBound..<min(start.lowerBound + Int(size) - 4, moov.endIndex)])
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

    /// Seconds added to the tracks other than the picture. A streamed film's sound already sits on the film's clock,
    /// while libVLC's picture runs a little early (its reordered frames, about 0.1 s measured): moving the sound with
    /// the picture made it that late. A clock counted from the seek starts at the keyframe libVLC was asked to start
    /// from: the anchor picture's own decode time is up to 0.2 s off (HEVC), and moved the sound with it.
    private var otherOffset: Double? {
        commonOffset.map { (abs($0) < Self.filmClockSlack ? 0 : anchor?.startedAt ?? $0) + soundDelay }
    }

    /// Below this, the anchor's offset is libVLC's picture delay, not a clock counted from zero.
    private static let filmClockSlack = 2.0

    /// The `moof` with each track's offset added to its decode time (64-bit, the only kind libVLC writes).
    private func shifted(_ moof: MP4Box) -> Data {
        guard let commonOffset, let otherOffset, commonOffset != 0 || otherOffset != 0 else { return moof.data }
        var data = moof.data
        for traf in MP4Box.ranges(in: data, moof.headerLength..<data.count) where traf.type == "traf" {
            let boxes = MP4Box.ranges(in: data, (traf.range.lowerBound + 8)..<traf.range.upperBound)
            guard let header = boxes.first(where: { $0.type == "tfhd" }), let time = boxes.first(where: { $0.type == "tfdt" }),
                  let track = Data(data[header.range]).uint32(at: 12), let timescale = timescales[track],
                  data[time.range.lowerBound + 8] == 1, let raw = Data(data[time.range]).uint64(at: 12) else { continue }
            let offset = track == video?.track ? commonOffset : otherOffset
            let ticks = UInt64(max(Double(raw) + (offset * timescale).rounded(), 0))
            data.replaceSubrange((time.range.lowerBound + 12)..<(time.range.lowerBound + 20), with: withUnsafeBytes(of: ticks.bigEndian) { Data($0) })
        }
        return data
    }

    /// Nil for a fragment dropped before the anchor keyframe.
    private mutating func fragment(from moof: MP4Box) -> PendingFragment? {
        guard let video else { return PendingFragment(data: moof.data) }
        var videoTime: Double?
        var startsWithKeyframe = false
        for traf in moof.children where traf.type == "traf" {
            guard let trackHeader = traf.child("tfhd")?.payload, trackHeader.uint32(at: 4) == video.track,
                  let time = Self.decodeTime(traf.child("tfdt")?.payload) else { continue }
            videoTime = Double(time) / video.timescale
            startsWithKeyframe = Self.firstSampleFlags(run: traf.child("trun")?.payload, trackHeader: trackHeader) & Self.nonSyncSample == 0
        }
        if commonOffset == nil {
            guard let anchor else { commonOffset = 0; return fragment(moof, videoTime, startsWithKeyframe) }
            guard let raw = videoTime else { return nil }
            videoFragmentsSeen += 1
            if let startedAt = anchor.startedAt {
                // The first frame is the one libVLC mistimes; the next one is a frame after where it started.
                if videoFragmentsSeen == 2 { expectedAnchor = raw + anchor.time - startedAt }
                guard startsWithKeyframe, let expectedAnchor, raw >= expectedAnchor - Self.anchorSlack else { return nil }
            } else {
                guard startsWithKeyframe else { return nil }
            }
            commonOffset = anchor.time - raw
        }
        return fragment(moof, videoTime, startsWithKeyframe)
    }

    private mutating func fragment(_ moof: MP4Box, _ videoTime: Double?, _ startsWithKeyframe: Bool) -> PendingFragment {
        PendingFragment(data: shifted(moof), videoTime: videoTime.map { $0 + (commonOffset ?? 0) },
                        startsWithKeyframe: startsWithKeyframe, headerLength: moof.headerLength)
    }

    /// The picture's samples moved onto an even decode beat, at the presentation time their display order gives, else
    /// the one libVLC wrote; written as a signed composition offset (version 1). A fragment without
    /// composition offsets is left as it is.
    /// - Parameter samples: the `mdat` payload, the samples in order.
    private mutating func retimed(_ moof: Data, headerLength: Int, samples: Data) -> Data {
        guard let frameDuration, let video else { return moof }
        let beat = frameDuration * video.timescale
        var data = moof
        for traf in MP4Box.ranges(in: data, headerLength..<data.count) where traf.type == "traf" {
            let boxes = MP4Box.ranges(in: data, (traf.range.lowerBound + 8)..<traf.range.upperBound)
            guard let header = boxes.first(where: { $0.type == "tfhd" }), let time = boxes.first(where: { $0.type == "tfdt" }),
                  let run = boxes.first(where: { $0.type == "trun" }),
                  Data(data[header.range]).uint32(at: 12) == video.track, data[time.range.lowerBound + 8] == 1,
                  let decodeStart = Data(data[time.range]).uint64(at: 12) else { continue }
            let headerBox = Data(data[header.range]), runBox = Data(data[run.range])
            guard let headerFlags = headerBox.uint32(at: 8).map({ $0 & 0xFF_FFFF }), let runFlags = runBox.uint32(at: 8).map({ $0 & 0xFF_FFFF }),
                  let count = runBox.uint32(at: 12), runFlags & 0x800 != 0,
                  runFlags & 0x100 != 0 || headerFlags & 0x8 != 0 else { continue }
            let signed = runBox[runBox.startIndex + 8] == 1
            let fields = [0x100, 0x200, 0x400, 0x800].filter { runFlags & UInt32($0) != 0 }.count
            let first = 16 + (runFlags & 0x1 != 0 ? 4 : 0) + (runFlags & 0x4 != 0 ? 4 : 0)
            let ctsField = 4 * [0x100, 0x200, 0x400].filter { runFlags & UInt32($0) != 0 }.count
            // libVLC's default duration sits after the track id when no base offset or description index is written.
            let defaultDurationAt = 16 + (headerFlags & 0x1 != 0 ? 8 : 0) + (headerFlags & 0x2 != 0 ? 4 : 0)
            let defaultDuration = Double(headerBox.uint32(at: defaultDurationAt) ?? 0)
            var decode = Double(decodeStart)
            var newStart: Double?
            let sizeField = runFlags & 0x100 != 0 ? 4 : 0
            let defaultSizeAt = defaultDurationAt + (headerFlags & 0x8 != 0 ? 4 : 0)
            // The samples start where the run says, counted from the `moof` (default-base-is-moof); the `mdat` may
            // hold another track's samples first.
            let dataOffset = runFlags & 0x1 != 0 ? Int(Int32(bitPattern: runBox.uint32(at: 16) ?? 0)) : data.count + 8
            var sampleStart = samples.startIndex + max(dataOffset - (data.count + 8), 0)
            for sample in 0..<Int(count) {
                let at = first + sample * fields * 4
                let duration = runFlags & 0x100 != 0 ? Double(runBox.uint32(at: at) ?? 0) : defaultDuration
                let rawOffset = runBox.uint32(at: at + ctsField) ?? 0
                var presentation = decode + (signed ? Double(Int32(bitPattern: rawOffset)) : Double(rawOffset))
                let size = Int((runFlags & 0x200 != 0 ? runBox.uint32(at: at + sizeField) : headerBox.uint32(at: defaultSizeAt)) ?? 0)
                let sampleEnd = min(sampleStart + size, samples.endIndex)
                if presentationShift == nil {
                    presentationShift = anchor.map { $0.time * video.timescale - presentation } ?? 0
                    // A file that gives both times (MP4) starts a reordered film with a gap between them, and libVLC
                    // then writes right ones; from Matroska, which gives one, both are equal here and it guesses.
                    if presentation > decode, anchor != nil { pictureOrder = nil }
                }
                presentation += presentationShift ?? 0
                if let (order, isIDR) = pictureOrder?.order(of: samples[sampleStart..<sampleEnd]) {
                    // libVLC's time is right for the first keyframe only (it is the anchor); keyframes later on,
                    // those the index does not list, come a few frames off. An IDR picture closes what came before.
                    if orderBase == nil { orderBase = (presentation, order) }
                    else if isIDR, let latestPresentation { orderBase = (latestPresentation + beat, order) }
                    orderStep = Self.orderStep(after: previousOrder, order, known: orderStep)
                    previousOrder = order
                    if let orderBase { presentation = orderBase.time + Double(order - orderBase.order) / Double(orderStep) * beat }
                    latestPresentation = max(latestPresentation ?? presentation, presentation)
                }
                sampleStart = sampleEnd
                decode += duration
                let newDecode = nextDecodeTime ?? (presentation - Double(decodeLead) * beat)
                nextDecodeTime = newDecode + beat
                newStart = newStart ?? newDecode
                let offset = Int32(clamping: Int64((presentation - newDecode).rounded()))
                Self.write(UInt32(bitPattern: offset), into: &data, at: run.range.lowerBound + at + ctsField)
                if runFlags & 0x100 != 0 { Self.write(UInt32(beat.rounded()), into: &data, at: run.range.lowerBound + at) }
            }
            if runFlags & 0x100 == 0 { Self.write(UInt32(beat.rounded()), into: &data, at: header.range.lowerBound + defaultDurationAt) }
            data[run.range.lowerBound + 8] = 1
            let ticks = UInt64(max(newStart ?? 0, 0).rounded())
            data.replaceSubrange((time.range.lowerBound + 12)..<(time.range.lowerBound + 20), with: withUnsafeBytes(of: ticks.bigEndian) { Data($0) })
        }
        return data
    }

    /// x264 counts display order in fields, two per frame; Apple's encoder counts frames, one each. Orders always
    /// differ by a multiple of the step: an odd difference between two pictures proves a step of one. Taking two
    /// for granted played a VideoToolbox film twice too fast, its picture frozen halfway while the sound went on.
    static func orderStep(after previous: Int?, _ order: Int, known: Int) -> Int {
        guard let previous, (order - previous) % 2 != 0 else { return known }
        return 1
    }

    private static func write(_ value: UInt32, into data: inout Data, at offset: Int) {
        data.replaceSubrange(offset..<(offset + 4), with: withUnsafeBytes(of: value.bigEndian) { Data($0) })
    }

    private static let nonSyncSample: UInt32 = 0x0001_0000
    /// Frames between two listed keyframes are far shorter than this; the next listed one is seconds away.
    private static let anchorSlack = 1.0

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
