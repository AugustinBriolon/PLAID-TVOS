import Foundation
import Testing
@testable import Plaid

/// Subtitles read from a film's bytes as they stream past (ADR 0060): lines the index leaves out, compressed lines,
/// and Blu-ray pictures.
struct FilmSubtitleReadingTests {
    private func block(_ track: UInt8, _ relative: Int16, _ payload: Data) -> Data {
        Data([0x80 | track, UInt8(UInt16(bitPattern: relative) >> 8), UInt8(UInt16(bitPattern: relative) & 0xFF), 0]) + payload
    }

    /// A cluster at 10 s (1 ms ticks): a picture frame of track 1, a line of track 3 in a group lasting 1.5 s, a
    /// SimpleBlock line of track 3 at 12 s, as muxers write them, with a CRC-32 first as ffmpeg does.
    private var cluster: Data {
        let picture = MKV.element([0xA3], block(1, 0, Data(repeating: 7, count: 100)))
        let group = MKV.element([0xA0], MKV.element([0xA1], block(3, 500, Data("Bonjour".utf8))) + MKV.element([0x9B], MKV.number(1500)))
        let simple = MKV.element([0xA3], block(3, 2000, Data("Salut".utf8)))
        let content = MKV.element([0xBF], Data(count: 4)) + MKV.element([0xE7], MKV.number(10_000)) + picture + group + simple
        return MKV.element([0x1F, 0x43, 0xB6, 0x75], content, wideSize: true)
    }

    @Test func theLinesOfATrackComeOutWhateverTheChunksAndWhereverTheBytesStart() {
        let expected = [MatroskaBlockReader.Block(track: 3, time: 10.5, duration: 1.5, data: Data("Bonjour".utf8)),
                        MatroskaBlockReader.Block(track: 3, time: 12, duration: nil, data: Data("Salut".utf8))]
        // Bytes that start mid-film, before a cluster: the reader waits for it.
        let stream = Data([0x42, 0x13, 0x1F, 0x43, 0x00, 0xA3]) + cluster + cluster
        var whole = MatroskaBlockReader(tracks: [3], timecodeScale: 1_000_000)
        #expect(whole.append(stream) == expected + expected)
        var byteByByte = MatroskaBlockReader(tracks: [3], timecodeScale: 1_000_000)
        #expect(stream.map { byteByByte.append(Data([$0])) }.flatMap { $0 } == expected + expected)
        #expect(byteByByte.reached == 12)
        var other = MatroskaBlockReader(tracks: [9], timecodeScale: 1_000_000)
        #expect(other.append(stream).isEmpty)
        #expect(other.reached == 12, "the film's time still moves with the other tracks")
    }

    @Test func compressedLinesAreExpanded() throws {
        // As Python's zlib.compress writes it, header and checksum included.
        let zlib = Data(hex: "789c73cacfcbca2f2d5238bc40a124bfb418003115064e")
        #expect(MatroskaCompression.zlib.expand(zlib).map { String(decoding: $0, as: UTF8.self) } == "Bonjour à tous")
        #expect(MatroskaCompression.headerStripping(Data("Bon".utf8)).expand(Data("jour".utf8)) == Data("Bonjour".utf8))
        let track = MatroskaSubtitleTrack(number: 3, index: 2, codec: "S_TEXT/UTF8", language: "fre", name: nil, isEncoded: true, compression: .zlib)
        #expect(track.isReadableText)
        #expect(Matroska.subtitleText(zlib, track: track) == "Bonjour à tous")
    }

    @Test func aTrackSaysHowItsBlocksAreCompressed() {
        func track(_ encoding: Data) -> MatroskaSubtitleTrack? {
            let entry = MKV.element([0xAE], MKV.element([0xD7], MKV.number(3, bytes: 1)) + MKV.element([0x83], MKV.number(0x11, bytes: 1))
                + MKV.element([0x86], Data("S_TEXT/UTF8".utf8)) + MKV.element([0x6D, 0x80], MKV.element([0x62, 0x40], encoding)))
            var head = MatroskaHead()
            Matroska.read(MKV.element([0x16, 0x54, 0xAE, 0x6B], entry), into: &head)
            return head.subtitleTracks.first
        }
        let zlib = MKV.element([0x50, 0x34], MKV.element([0x42, 0x54], MKV.number(0, bytes: 1)))
        #expect(track(zlib)?.compression == .zlib)
        let stripped = MKV.element([0x50, 0x34], MKV.element([0x42, 0x54], MKV.number(3, bytes: 1)) + MKV.element([0x42, 0x55], Data([0xAB])))
        #expect(track(stripped)?.compression == .headerStripping(Data([0xAB])))
        let encrypted = MKV.element([0x50, 0x33], MKV.number(1, bytes: 1)) + MKV.element([0x50, 0x35], Data())
        #expect(track(encrypted)?.compression == nil)
        #expect(track(encrypted)?.isReadableText == false, "encrypted lines are not read")
    }

    @Test func aBluRayPictureIsDecodedAsInkOnPaper() throws {
        func segment(_ type: UInt8, _ body: [UInt8]) -> Data { Data([type, UInt8(body.count >> 8), UInt8(body.count & 0xFF)] + body) }
        // One object of 4 × 2 at (100, 900): white letters (palette 1) on clear (0), as run-length coded pixels.
        let composition = segment(0x16, [7, 128, 4, 56, 0x10, 0, 1, 0x80, 0, 0, 1, 0, 1, 0, 0, 0, 100, 3, 132])
        let palette = segment(0x14, [0, 0, 0, 16, 128, 128, 0, 1, 235, 128, 128, 255])
        let pixels: [UInt8] = [1, 1, 0, 2, 0, 0] + [0, 0x82, 1, 0, 0]
        let object = segment(0x15, [0, 1, 0, 0xC0, 0, 0, UInt8(pixels.count + 4), 0, 4, 0, 2] + pixels)
        let picture = try #require(PGSPicture(block: composition + palette + object + segment(0x80, [])))
        let shown = try #require(picture.objects.first)
        #expect((shown.x, shown.y, shown.width, shown.height) == (100, 900, 4, 2))
        #expect(shown.gray == [20, 20, 255, 255, 20, 20, 255, 255], "white letters come out dark, the clear around them white")
        let clear = try #require(PGSPicture(block: segment(0x16, [7, 128, 4, 56, 0x10, 0, 2, 0, 0, 0, 0]) + segment(0x80, [])))
        #expect(clear.isEmpty, "a composition with no object takes the line off the screen")
        #expect(PGSPicture(block: Data([0x16, 0, 40])) == nil, "cut short")
    }

    @Test func linesReadAsTheFilmConvertsComeInShorterFiles() {
        let playlist = HLSSubtitles.playlist(duration: 25, segment: 10)
        #expect(playlist.contains("#EXT-X-TARGETDURATION:10\n"))
        #expect(playlist.contains("#EXTINF:10.000,\nsubtitles1.vtt\n#EXTINF:5.000,\nsubtitles2.vtt\n#EXT-X-ENDLIST"))
        #expect(HLSSubtitles.lines([SubtitleLine(start: 12, end: 14, text: "a")], inSegment: 1, segment: 10).count == 1)
    }
}
