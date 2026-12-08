import Foundation
import Testing
@testable import Plaid

/// Builds the few Matroska elements the reader looks at.
enum MKV {
    /// An element with a one-byte size (payloads here stay under 127 bytes) or an 8-byte one.
    static func element(_ id: [UInt8], _ payload: Data, wideSize: Bool = false) -> Data {
        let size = wideSize ? [0x01] + withUnsafeBytes(of: UInt64(payload.count).bigEndian) { Array($0.dropFirst()) } : [UInt8(0x80 | payload.count)]
        return Data(id + size) + payload
    }

    static func number(_ value: UInt64, bytes: Int = 2) -> Data {
        Data(withUnsafeBytes(of: value.bigEndian) { Array($0.suffix(bytes)) })
    }

    static let header = element([0x1A, 0x45, 0xDF, 0xA3], Data([0x42, 0x82, 0x88]) + Data("matroska".utf8))
    static let info = element([0x15, 0x49, 0xA9, 0x66], element([0x2A, 0xD7, 0xB1], number(1_000_000, bytes: 3))
        + element([0x44, 0x89], Data(withUnsafeBytes(of: Double(90_000).bitPattern.bigEndian) { Array($0) })))
    static let tracks = element([0x16, 0x54, 0xAE, 0x6B],
                                element([0xAE], element([0xD7], number(2, bytes: 1)) + element([0x83], number(2, bytes: 1)))
                                    + element([0xAE], element([0xD7], number(1, bytes: 1)) + element([0x83], number(1, bytes: 1))))

    static func seek(to id: [UInt8], at position: UInt64) -> Data {
        element([0x4D, 0xBB], element([0x53, 0xAB], Data(id)) + element([0x53, 0xAC], number(position)))
    }

    static func cuePoint(_ milliseconds: UInt64, track: UInt64) -> Data {
        element([0xBB], element([0xB3], number(milliseconds, bytes: 3)) + element([0xB7], element([0xF7], number(track, bytes: 1))))
    }
}

struct AirPlayVideoPlanTests {
    @Test func theStartOfAFileGivesItsClockLengthVideoTrackAndWhereTheCuesAre() throws {
        let seekTable = MKV.element([0x11, 0x4D, 0x9B, 0x74], MKV.seek(to: [0x1C, 0x53, 0xBB, 0x6B], at: 5000))
        let segment = MKV.element([0x18, 0x53, 0x80, 0x67], seekTable + MKV.info + MKV.tracks, wideSize: true)
        let head = try #require(Matroska.head(MKV.header + segment))

        #expect(head.timecodeScale == 1_000_000)
        #expect(head.duration == 90)
        #expect(head.videoTrack == 1)
        #expect(head.segmentStart == MKV.header.count + 12)
        #expect(head.positions[Matroska.cues] == head.segmentStart + 5000)
    }

    @Test func aFileThatIsNotMatroskaGivesNothing() {
        #expect(Matroska.head(Data("ftypisom, an MP4 file".utf8)) == nil)
        #expect(Matroska.head(Data()) == nil)
    }

    @Test func infoAndTracksFetchedOnTheirOwnCompleteTheHead() {
        var head = MatroskaHead()
        Matroska.read(MKV.info + Data("bytes after the element".utf8), into: &head)
        Matroska.read(MKV.tracks, into: &head)
        #expect(head.duration == 90 && head.videoTrack == 1)
    }

    @Test func theCuesGiveTheVideoKeyframesInSeconds() {
        var head = MatroskaHead()
        head.videoTrack = 1
        let points = MKV.cuePoint(0, track: 1) + MKV.cuePoint(2500, track: 1) + MKV.cuePoint(3000, track: 2) + MKV.cuePoint(10_000, track: 1)
        let cues = MKV.element([0x1C, 0x53, 0xBB, 0x6B], points)
        #expect(Matroska.keyframes(cues: cues, head: head) == [0, 2.5, 10])
        #expect(Matroska.elementLength(cues.prefix(8)) == cues.count)
    }

    @Test func thePlanCutsOnKeyframesAtLeastTheTargetApartAndCoversTheFilm() throws {
        let plan = try #require(HLSPlan(keyframes: [0, 2, 4, 6, 7, 11, 14, 25], duration: 30, targetDuration: 6))
        #expect(plan.segments.map(\.start) == [0, 6, 14, 25])
        #expect(plan.segments.map(\.duration) == [6, 8, 11, 5])
        #expect(plan.index(at: 0) == 0 && plan.index(at: 13.9) == 1 && plan.index(at: 14) == 2 && plan.index(at: 99) == 3)
        #expect(plan.keyframe(before: 14) == 11 && plan.keyframe(before: 0) == nil && plan.keyframe(before: 6.5) == 6)
        #expect(plan.playlist.contains("#EXT-X-PLAYLIST-TYPE:VOD") && plan.playlist.contains("#EXT-X-TARGETDURATION:11"))
        #expect(plan.playlist.contains("#EXTINF:8.00000,\nsegment1.m4s") && plan.playlist.hasSuffix("segment3.m4s\n#EXT-X-ENDLIST\n"))
    }

    @Test func aPlaylistLoadedMidFilmTellsTheTVWhereToBegin() throws {
        let plan = try #require(HLSPlan(keyframes: [0, 2, 4, 6, 7, 11, 14, 25], duration: 30, targetDuration: 6))
        #expect(plan.playlist(start: 183.5).contains("#EXT-X-PLAYLIST-TYPE:VOD\n#EXT-X-START:TIME-OFFSET=183.500,PRECISE=YES\n"))
        #expect(!plan.playlist(start: 0).contains("EXT-X-START") && !plan.playlist.contains("EXT-X-START"))
    }

    @Test func aFileWithoutUsableKeyframesHasNoPlan() {
        #expect(HLSPlan(keyframes: [], duration: 30) == nil)
        #expect(HLSPlan(keyframes: [0], duration: 30) == nil)
        #expect(HLSPlan(keyframes: [0, 2], duration: 0) == nil)
    }
}
