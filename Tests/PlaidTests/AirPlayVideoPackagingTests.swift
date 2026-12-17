import Foundation
import Testing
@testable import Plaid

/// Builds the boxes libVLC writes (one frame per fragment), small enough to read in a test.
private enum MP4 {
    static func box(_ type: String, _ payload: Data = Data()) -> Data {
        bytes(UInt32(payload.count + 8)) + Data(type.utf8) + payload
    }

    static func bytes(_ value: UInt32) -> Data { withUnsafeBytes(of: value.bigEndian) { Data($0) } }
    static func bytes(_ value: UInt64) -> Data { withUnsafeBytes(of: value.bigEndian) { Data($0) } }

    /// A one-sample video fragment's decode time and composition offset, as written.
    static func timing(_ fragment: Data) -> (UInt64, Int32)? {
        guard let tfdt = fragment.range(of: Data("tfdt".utf8)), let trun = fragment.range(of: Data("trun".utf8)) else { return nil }
        let time = fragment[(tfdt.upperBound + 4)..<(tfdt.upperBound + 12)].reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
        let flags = fragment[(trun.upperBound + 1)..<(trun.upperBound + 4)].reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
        let at = trun.upperBound + 12 + (flags & 0x4 != 0 ? 4 : 0)
        let offset = fragment[at..<(at + 4)].reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
        return (time, Int32(bitPattern: offset))
    }

    /// `ftyp` and a `moov` with a video track (id 1, 1 000 ticks a second, `hev1`) and a sound track (id 2).
    static var header: Data {
        box("ftyp", Data("iso5".utf8)) + box("moov", track(1, handler: "vide", entry: "hev1") + track(2, handler: "soun", entry: "mp4a"))
    }

    private static func track(_ id: UInt32, handler: String, entry: String) -> Data {
        let trackHeader = box("tkhd", Data(count: 12) + bytes(id))
        let mediaHeader = box("mdhd", Data(count: 12) + bytes(UInt32(1000)))
        let handlerBox = box("hdlr", Data(count: 8) + Data(handler.utf8))
        let samples = box("minf", box("stbl", box("stsd", Data(count: 8) + box(entry))))
        return box("trak", trackHeader + box("mdia", mediaHeader + handlerBox + samples))
    }

    /// One frame of `track`, as libVLC writes it: default sample flags in `tfhd`, a keyframe's own in `trun`.
    static func fragment(track: UInt32 = 1, at milliseconds: UInt64, keyframe: Bool = false, duration: UInt32 = 0,
                         compositionOffset: UInt32? = nil, payload: String = "frame") -> Data {
        let nonSync = bytes(UInt32(0x0101_0000))
        // Flags 0x38: default duration, size and sample flags, as libVLC writes them.
        let trackHeader = box("tfhd", bytes(UInt32(0x02_0038)) + bytes(track) + bytes(duration) + Data(count: 4) + nonSync)
        let time = box("tfdt", bytes(UInt32(0x0100_0000)) + bytes(milliseconds))
        // With a composition offset: one per sample (flag 0x800), as libVLC writes them for reordered frames.
        let offsetFlag: UInt32 = compositionOffset == nil ? 0 : 0x800
        let offset = compositionOffset.map(bytes) ?? Data()
        let run = keyframe
            ? box("trun", bytes(0x5 | offsetFlag) + bytes(UInt32(1)) + bytes(UInt32(0x70)) + bytes(UInt32(0x0200_0000)) + offset)
            : box("trun", bytes(0x1 | offsetFlag) + bytes(UInt32(1)) + bytes(UInt32(0x6c)) + offset)
        return box("moof", box("mfhd", Data(count: 8)) + box("traf", trackHeader + time + run)) + box("mdat", Data(payload.utf8))
    }
}

struct AirPlayVideoPackagingTests {
    private func fragments(_ pieces: [FragmentedMP4Reader.Piece]) -> [FragmentedMP4Reader.Fragment] {
        pieces.compactMap { if case .fragment(let fragment) = $0 { fragment } else { nil } }
    }

    @Test func theHeaderComesOnceBeforeTheFirstFragmentTaggedForApple() throws {
        var reader = FragmentedMP4Reader()
        let pieces = try reader.append(MP4.header + MP4.fragment(at: 0, keyframe: true) + MP4.fragment(at: 40))
        guard case .header(let header) = pieces.first else { Issue.record("no header first"); return }
        #expect(header.count == MP4.header.count)
        #expect(header.range(of: Data("hvc1".utf8)) != nil)
        #expect(header.range(of: Data("hev1".utf8)) == nil)
        #expect(pieces.count == 3 && fragments(pieces).count == 2)
    }

    @Test func aFragmentSaysWhenItsVideoStartsAndWhetherOnAKeyframe() throws {
        var reader = FragmentedMP4Reader()
        let stream = MP4.header + MP4.fragment(at: 2000, keyframe: true) + MP4.fragment(at: 2040) + MP4.fragment(track: 2, at: 96_000)
        let read = fragments(try reader.append(stream))
        #expect(read.map(\.videoTime) == [2.0, 2.04, nil])
        #expect(read.map(\.startsWithKeyframe) == [true, false, false])
        #expect(read[1].data == MP4.fragment(at: 2040))
    }

    @Test func bytesCutAnywhereGiveTheSamePieces() throws {
        let stream = MP4.header + MP4.fragment(at: 0, keyframe: true) + MP4.fragment(track: 2, at: 0) + MP4.fragment(at: 40)
        var whole = FragmentedMP4Reader()
        let expected = try whole.append(stream)
        var byByte = FragmentedMP4Reader()
        let pieces = try stream.flatMap { try byByte.append(Data([$0])) }
        #expect(pieces == expected)
    }

    @Test func aBoxSmallerThanItsOwnHeaderIsRefused() {
        var reader = FragmentedMP4Reader()
        #expect(throws: FragmentedMP4Reader.MalformedStream.self) {
            _ = try reader.append(MP4.bytes(UInt32(4)) + Data("moof".utf8))
        }
    }

    @Test func aSegmentStartsOnAKeyframeAndLastsAtLeastTheTarget() throws {
        var reader = FragmentedMP4Reader()
        var segmenter = HLSSegmenter(targetDuration: 4)
        // A keyframe every 2 s, a frame every second, sound in between.
        var stream = MP4.header
        for second in 0..<10 {
            stream += MP4.fragment(at: UInt64(second) * 1000, keyframe: second % 2 == 0, payload: "v\(second)")
            stream += MP4.fragment(track: 2, at: UInt64(second) * 48_000, payload: "a\(second)")
        }
        var segments: [HLSSegmenter.Segment] = []
        for fragment in fragments(try reader.append(stream)) {
            if let segment = segmenter.add(fragment) { segments.append(segment) }
        }
        if let last = segmenter.finish() { segments.append(last) }

        #expect(segments.map(\.index) == [0, 1, 2])
        #expect(segments.map(\.duration) == [4, 4, 2])
        #expect(segments[1].data.range(of: Data("v4".utf8)) != nil && segments[1].data.range(of: Data("a7".utf8)) != nil)
        #expect(segments[0].data.range(of: Data("v4".utf8)) == nil)
    }

    @Test func aStreamWithoutVideoGivesNoSegment() throws {
        var reader = FragmentedMP4Reader()
        var segmenter = HLSSegmenter()
        let closed = fragments(try reader.append(MP4.header + MP4.fragment(track: 2, at: 0))).compactMap { segmenter.add($0) }
        #expect(closed.isEmpty && segmenter.finish() == nil)
    }

    @Test func thePlaylistListsTheSegmentsKeptAndEndsOnlyWhenComplete() {
        let live = HLSPlaylist.text(segments: [(index: 7, duration: 4), (index: 8, duration: 5.5)], targetDuration: 4, kind: .growing(isComplete: false))
        #expect(live == """
        #EXTM3U
        #EXT-X-VERSION:7
        #EXT-X-TARGETDURATION:6
        #EXT-X-MEDIA-SEQUENCE:7
        #EXT-X-PLAYLIST-TYPE:EVENT
        #EXT-X-START:TIME-OFFSET=0
        #EXT-X-INDEPENDENT-SEGMENTS
        #EXT-X-MAP:URI="init.mp4"
        #EXTINF:4.00000,
        segment7.m4s
        #EXTINF:5.50000,
        segment8.m4s

        """)
        let complete = HLSPlaylist.text(segments: [(index: 0, duration: 4)], targetDuration: 4, kind: .growing(isComplete: true))
        #expect(complete.hasSuffix("segment0.m4s\n#EXT-X-ENDLIST\n"))
    }

    @Test func theWindowWaitsWhenFarAheadAndDropsWhatIsFarBehind() {
        var limits = HLSWindow.Limits()
        (limits.ahead, limits.behind) = (3, 2)
        var window = HLSWindow(limits: limits)
        for index in 0..<4 { window.add(index: index, duration: 4) }
        #expect(!window.hasRoomAhead, "3 segments ready beyond the first, which the TV is still on")

        #expect(window.requested(1).isEmpty)
        #expect(window.hasRoomAhead)
        for index in 4..<8 { window.add(index: index, duration: 4) }
        #expect(window.requested(5) == [0, 1, 2])
        #expect(window.requested(4).isEmpty, "an older request never brings segments back or drops more")
        #expect(window.requested(6) == [3])
    }

    @Test func theWindowKeepsEverySegmentListedAndEndsThePlaylistWhenTheFilmDoes() {
        var window = HLSWindow()
        window.add(index: 0, duration: 4)
        window.add(index: 1, duration: 4)
        #expect(window.playlist.contains("segment0.m4s") && window.playlist.contains("segment1.m4s"))
        #expect(!window.playlist.contains("#EXT-X-ENDLIST"))
        window.finish()
        #expect(window.playlist.hasSuffix("#EXT-X-ENDLIST\n"))
    }

    @Test func aRequestHeadGivesItsMethodPathAndRange() {
        let head = Data("GET /token/segment3.m4s?x=1 HTTP/1.1\r\nHost: 192.168.1.2:5000\r\nrange: bytes=0-99\r\nAccept: */*".utf8)
        let request = HTTPRequestHead(head)
        #expect(request?.method == "GET")
        #expect(request?.path == "/token/segment3.m4s")
        #expect(request?.range == "bytes=0-99")
        #expect(HTTPRequestHead(Data("GET /a HTTP/1.1".utf8))?.range == nil)
        #expect(HTTPRequestHead(Data("nonsense".utf8)) == nil)
    }

    @Test func aRangeHeaderGivesTheBytesToSend() {
        #expect(HTTPResponseHead.byteRange("bytes=0-99", size: 1000) == 0..<100)
        #expect(HTTPResponseHead.byteRange("bytes=900-", size: 1000) == 900..<1000)
        #expect(HTTPResponseHead.byteRange("bytes=-100", size: 1000) == 900..<1000)
        #expect(HTTPResponseHead.byteRange("bytes=990-2000", size: 1000) == 990..<1000)
        #expect(HTTPResponseHead.byteRange(nil, size: 1000) == nil)
        #expect(HTTPResponseHead.byteRange("bytes=1000-", size: 1000) == nil)
        #expect(HTTPResponseHead.byteRange("lines=1-2", size: 1000) == nil)
    }

    @Test func aPartialAnswerSaysWhichBytesOfHowMany() {
        let partial = String(decoding: HTTPResponseHead.found(contentType: "video/mp4", size: 1000, range: 0..<100), as: UTF8.self)
        #expect(partial.hasPrefix("HTTP/1.1 206 Partial Content\r\n"))
        #expect(partial.contains("Content-Length: 100\r\n") && partial.contains("Content-Range: bytes 0-99/1000\r\n"))
        #expect(partial.hasSuffix("\r\n\r\n"))
        let whole = String(decoding: HTTPResponseHead.found(contentType: "video/mp4", size: 1000, range: nil), as: UTF8.self)
        #expect(whole.hasPrefix("HTTP/1.1 200 OK\r\n") && whole.contains("Content-Length: 1000\r\n"))
    }

    @Test func aShortJumpStaysInWhatIsKeptAndALongOneDoesNot() {
        let limits = HLSWindow.Limits() // 30 segments ahead, 15 behind, 4 s each
        #expect(limits.keeps(1010, playingAt: 1000))
        #expect(limits.keeps(990, playingAt: 1000))
        #expect(limits.keeps(1116, playingAt: 1000) && !limits.keeps(1117, playingAt: 1000))
        #expect(limits.keeps(944, playingAt: 1000) && !limits.keeps(943, playingAt: 1000))
    }

    @Test func theStreamBeginsAtItsFirstKeyframe() throws {
        var reader = FragmentedMP4Reader()
        var segmenter = HLSSegmenter(targetDuration: 4)
        var stream = MP4.header + MP4.fragment(track: 2, at: 0, payload: "early sound") + MP4.fragment(at: 500, payload: "orphan frame")
        stream += MP4.fragment(at: 1000, keyframe: true, payload: "first keyframe") + MP4.fragment(at: 2000, payload: "next frame")
        for fragment in fragments(try reader.append(stream)) { _ = segmenter.add(fragment) }
        let last = segmenter.finish()
        let segment = try #require(last)
        #expect(segment.data.range(of: Data("early sound".utf8)) == nil)
        #expect(segment.data.range(of: Data("orphan frame".utf8)) == nil)
        #expect(segment.data.range(of: Data("first keyframe".utf8)) != nil)
        #expect(segment.duration == 2)
    }

    @Test func aConversionStartedMidFilmCarriesTheFilmClock() throws {
        var reader = FragmentedMP4Reader(anchor: .init(time: 300))
        let pieces = try reader.append(MP4.header + MP4.fragment(at: 0, keyframe: true) + MP4.fragment(track: 2, at: 48_000))
        let read = fragments(pieces)
        #expect(read[0].videoTime == 300)
        // Video counts 1 000 ticks a second: 300 s later is 300 000 ticks, written over the fragment's decode time.
        #expect(read[0].data.range(of: MP4.bytes(UInt64(300_000))) != nil)
        // The sound track has its own tick rate (1 000 here too): 48 000 + 300 000.
        #expect(read[1].data.range(of: MP4.bytes(UInt64(348_000))) != nil)
        #expect(read[0].data.count == MP4.fragment(at: 0, keyframe: true).count)
    }

    @Test func aPlannedConversionCutsWhereThePlanSaysAndNumbersFromItsFirstSegment() throws {
        // Keyframes every 2 s; the plan cuts every 6 s: 0, 6, 12, 18 (20 s film).
        let plan = try #require(HLSPlan(keyframes: [0, 2, 4, 6, 8, 10, 12, 14, 16, 18], duration: 20, targetDuration: 6))
        var reader = FragmentedMP4Reader(anchor: .init(time: 6))
        var segmenter = HLSSegmenter(plan: plan, from: 1)
        var stream = MP4.header
        // libVLC counts from zero and its clock is a few milliseconds off the file's.
        for second in stride(from: 0, to: 14, by: 2) { stream += MP4.fragment(at: UInt64(second) * 1000 + 7, keyframe: true, duration: 2000) }
        var segments: [HLSSegmenter.Segment] = []
        for fragment in fragments(try reader.append(stream)) {
            if let segment = segmenter.add(fragment) { segments.append(segment) }
        }
        if let last = segmenter.finish() { segments.append(last) }
        #expect(segments.map(\.index) == [1, 2, 3])
        #expect(segments.map { ($0.duration * 10).rounded() / 10 } == [6, 6, 2])
    }

    @Test func aConversionThatKeepsTheFilmClockIsNotMovedTwice() throws {
        // libVLC sometimes writes the film's own time after a seek: 300 s already.
        var reader = FragmentedMP4Reader(anchor: .init(time: 300))
        let read = fragments(try reader.append(MP4.header + MP4.fragment(at: 300_000, keyframe: true) + MP4.fragment(track: 2, at: 300_000)))
        #expect(read[0].videoTime == 300)
        #expect(read[0].data == MP4.fragment(at: 300_000, keyframe: true), "nothing to move")
        #expect(read[1].data == MP4.fragment(track: 2, at: 300_000))
    }

    @Test func everythingBeforeTheAnchorKeyframeIsDroppedAndTheRestLandsOnTheFilmClock() throws {
        // As libVLC wrote a streamed film asked to start at the listed keyframe 594 s for an anchor at 604 s: its
        // first frame and first sound at zero, the rest on the film's clock, and a keyframe the index does not list.
        var reader = FragmentedMP4Reader(anchor: .init(time: 604, startedAt: 594))
        var stream = MP4.header + MP4.fragment(at: 0, keyframe: true, payload: "early keyframe") + MP4.fragment(track: 2, at: 0, payload: "early sound")
        stream += MP4.fragment(at: 594_040, payload: "second frame") + MP4.fragment(at: 595_000, keyframe: true, payload: "unlisted keyframe")
        stream += MP4.fragment(track: 2, at: 603_600, payload: "late sound")
        stream += MP4.fragment(at: 604_000, keyframe: true, payload: "anchor") + MP4.fragment(track: 2, at: 604_010, payload: "sound")
        let pieces = try reader.append(stream)
        let read = fragments(pieces)
        #expect(pieces.count == 3, "the header, then the anchor and what follows")
        #expect(read.compactMap(\.videoTime) == [604])
        #expect(read[0].data.range(of: Data("anchor".utf8)) != nil)
        #expect(read[1].data.range(of: MP4.bytes(UInt64(604_010))) != nil)
    }

    @Test func aStreamedFilmKeepsItsSoundClockWhenOnlyThePictureRunsEarly() throws {
        // libVLC's picture on a streamed film runs 0.1 s early; its sound is on the film's clock already.
        var reader = FragmentedMP4Reader(anchor: .init(time: 604))
        let read = fragments(try reader.append(MP4.header + MP4.fragment(at: 603_900, keyframe: true) + MP4.fragment(track: 2, at: 604_010)))
        #expect(read[0].videoTime == 604)
        #expect(read[1].data.range(of: MP4.bytes(UInt64(604_010))) != nil, "the sound is not moved")
    }

    @Test func aLocalFileCountingFromTheSeekLandsOnTheFilmClockToo() throws {
        // A local file: libVLC counts from the keyframe it started at (594 s), so the anchor at 604 s reads 10 s.
        var reader = FragmentedMP4Reader(anchor: .init(time: 604, startedAt: 594))
        let stream = MP4.header + MP4.fragment(at: 0, keyframe: true) + MP4.fragment(at: 40)
            + MP4.fragment(at: 10_000, keyframe: true) + MP4.fragment(track: 2, at: 10_020)
        let read = fragments(try reader.append(stream))
        #expect(read.compactMap(\.videoTime) == [604])
        #expect(read[1].data.range(of: MP4.bytes(UInt64(604_020))) != nil)
    }

    @Test func pictureDecodeTimesAreRewrittenOnAnEvenBeatKeepingPresentation() throws {
        // libVLC's uneven decode times: two frames at the same time, one of zero length. Presentation times (decode
        // plus composition offset) are 1.000, 1.080 and 1.040 s; at 1 000 ticks a second, 40 ticks a frame.
        var reader = FragmentedMP4Reader(frameDuration: 0.04)
        let stream = MP4.header
            + MP4.fragment(at: 1000, keyframe: true, duration: 0, compositionOffset: 0)
            + MP4.fragment(at: 1000, duration: 40, compositionOffset: 80)
            + MP4.fragment(at: 1040, duration: 40, compositionOffset: 0)
        let read = fragments(try reader.append(stream))
        // Decode times now 920, 960, 1000 (two frames of room); offsets keep the presentation times.
        #expect(MP4.timing(read[0].data)! == (920, 80))
        #expect(MP4.timing(read[1].data)! == (960, 120))
        #expect(MP4.timing(read[2].data)! == (1000, 40))
    }

    @Test func aFilmWithBothTimesIsPlacedByWhenItsKeyframeShows() throws {
        // As libVLC writes an MP4 film: its own clock, the keyframe decoded 80 ms before it shows at 604 s.
        var reader = FragmentedMP4Reader(anchor: .init(time: 604), frameDuration: 0.04)
        let stream = MP4.header
            + MP4.fragment(at: 603_900, keyframe: true, duration: 40, compositionOffset: 80)
            + MP4.fragment(at: 603_940, duration: 40, compositionOffset: 120)
            + MP4.fragment(track: 2, at: 604_000)
        let read = fragments(try reader.append(stream))
        let shown = read.prefix(2).compactMap { MP4.timing($0.data) }.map { Int64($0.0) + Int64($0.1) }
        #expect(shown == [604_000, 604_080])
        #expect(read[2].data.range(of: MP4.bytes(UInt64(604_000))) != nil, "the sound was right already")
    }

    @Test func theSoundOfAClockCountedFromTheSeekDoesNotFollowAMistimedKeyframe() throws {
        // As libVLC writes an HEVC film from Matroska: counted from the keyframe at 594 s, the next one 0.2 s early.
        var reader = FragmentedMP4Reader(anchor: .init(time: 604, startedAt: 594))
        let stream = MP4.header + MP4.fragment(at: 0, keyframe: true) + MP4.fragment(at: 40)
            + MP4.fragment(at: 9_800, keyframe: true) + MP4.fragment(track: 2, at: 10_020)
        let read = fragments(try reader.append(stream))
        #expect(read.compactMap(\.videoTime) == [604])
        #expect(read[1].data.range(of: MP4.bytes(UInt64(604_020))) != nil)
    }

    @Test func theSoundGetsBackWhatLibVLCTookOffForTheOutputLatency() throws {
        // libVLC wrote the sound a second early while the phone's sound went to an AirPlay TV.
        var reader = FragmentedMP4Reader(anchor: .init(time: 604), soundDelay: 1)
        let read = fragments(try reader.append(MP4.header + MP4.fragment(at: 604_000, keyframe: true) + MP4.fragment(track: 2, at: 603_010)))
        #expect(read[0].videoTime == 604)
        #expect(read[1].data.range(of: MP4.bytes(UInt64(604_010))) != nil)
    }
}

