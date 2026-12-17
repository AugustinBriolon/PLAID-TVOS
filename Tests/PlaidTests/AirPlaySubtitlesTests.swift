import Foundation
import Testing
@testable import Plaid

struct AirPlaySubtitlesTests {
    private static func track(_ number: UInt64, type: UInt64, codec: String, extra: Data = Data()) -> Data {
        MKV.element([0xAE], MKV.element([0xD7], MKV.number(number, bytes: 1)) + MKV.element([0x83], MKV.number(type, bytes: 1))
            + MKV.element([0x86], Data(codec.utf8)) + extra)
    }

    private static let french = MatroskaSubtitleTrack(number: 3, index: 2, codec: "S_TEXT/UTF8", language: "fre", name: "Français", isEncoded: false)

    @Test func theTracksElementListsSubtitleTracksWithTheirPlaceCodecAndLanguage() {
        let tracks = MKV.element([0x16, 0x54, 0xAE, 0x6B],
                                 Self.track(1, type: 1, codec: "V_MPEG4/ISO/AVC") + Self.track(2, type: 2, codec: "A_AC3")
                                    + Self.track(3, type: 0x11, codec: "S_TEXT/UTF8",
                                                 extra: MKV.element([0x22, 0xB5, 0x9C], Data("fre".utf8)) + MKV.element([0x53, 0x6E], Data("Français".utf8)))
                                    + Self.track(4, type: 0x11, codec: "S_HDMV/PGS")
                                    + Self.track(5, type: 0x11, codec: "S_TEXT/ASS", extra: MKV.element([0x6D, 0x80], Data([0x00]))))
        var head = MatroskaHead()
        Matroska.read(tracks, into: &head)
        #expect(head.videoTrack == 1)
        #expect(head.subtitleTracks.first == Self.french)
        #expect(head.subtitleTracks.map(\.index) == [2, 3, 4], "libVLC numbers the tracks in the file's order, from 0")
        #expect(head.subtitleTracks.map(\.isReadableText) == [true, false, false], "pictures and compressed lines are not read")
    }

    @Test func theCuesSayWhereEachLineOfATrackIs() {
        func point(_ milliseconds: UInt64, track: UInt64, relative: UInt64?) -> Data {
            var position = MKV.element([0xF7], MKV.number(track, bytes: 1)) + MKV.element([0xF1], MKV.number(1000))
            if let relative { position += MKV.element([0xF0], MKV.number(relative)) + MKV.element([0xB2], MKV.number(2000)) }
            return MKV.element([0xBB], MKV.element([0xB3], MKV.number(milliseconds, bytes: 3)) + MKV.element([0xB7], position))
        }
        let cues = MKV.element([0x1C, 0x53, 0xBB, 0x6B], point(6000, track: 3, relative: 70) + point(1000, track: 1, relative: 0)
            + point(2000, track: 3, relative: 50) + point(9000, track: 3, relative: nil))
        var head = MatroskaHead()
        head.segmentStart = 40
        let lines = Matroska.subtitleCues(cues: cues, head: head, track: 3)
        #expect(lines == [MatroskaSubtitleCue(time: 2, duration: 2, cluster: 1040, relative: 50),
                          MatroskaSubtitleCue(time: 6, duration: 2, cluster: 1040, relative: 70)],
                "in film order, the other tracks and a line with no position left out")
    }

    @Test func aBlockGivesItsLineAndLength() {
        func block(_ track: UInt8, _ text: String) -> Data { Data([0x80 | track, 0x00, 0x00, 0x00]) + Data(text.utf8) }
        let head = MatroskaHead()
        let group = MKV.element([0xA0], MKV.element([0xA1], block(3, "Bonjour é")) + MKV.element([0x9B], MKV.number(1500)))
        let read = Matroska.subtitleBlock(group + Data([0xFF, 0xFF]), track: Self.french, head: head)
        #expect(read?.text == "Bonjour é")
        #expect(read?.duration == 1.5)
        #expect(Matroska.subtitleBlock(MKV.element([0xA3], block(3, "Salut")), track: Self.french, head: head)?.text == "Salut")
        #expect(Matroska.subtitleBlock(MKV.element([0xA3], block(4, "Autre piste")), track: Self.french, head: head) == nil)
        #expect(Matroska.subtitleBlock(group.prefix(8), track: Self.french, head: head) == nil, "cut short")
        let styled = MatroskaSubtitleTrack(number: 3, index: 2, codec: "S_TEXT/ASS", language: nil, name: nil, isEncoded: false)
        let line = "12,0,Default,,0,0,0,,{\\i1}Bonjour{\\i0}, toi\\Nla suite"
        #expect(Matroska.subtitleBlock(MKV.element([0xA3], block(3, line)), track: styled, head: head)?.text == "Bonjour, toi\nla suite")
    }

    @Test func aClustersContentStartsAfterItsHeader() {
        #expect(Matroska.clusterHeaderLength(Data([0x1F, 0x43, 0xB6, 0x75, 0x01, 0, 0, 0, 0, 0, 0x10, 0x00, 0xE7])) == 12)
        #expect(Matroska.clusterHeaderLength(Data([0xA3, 0x81, 0x00])) == nil)
    }

    @Test func aWebVTTFileKeepsItalicsAndNothingThatBreaksACue() {
        let file = WebVTT.file([
            SubtitleLine(start: 3723.45, end: 3725, text: "<font color=\"#fff\">Tom & <i>Jerry</i></font>\r\n\r\n--> là"),
            SubtitleLine(start: 10, end: 10, text: "sans durée"),
        ])
        #expect(file == "WEBVTT\nX-TIMESTAMP-MAP=MPEGTS:0,LOCAL:00:00:00.000\n\n01:02:03.450 --> 01:02:05.000\nTom &amp; <i>Jerry</i>\n-> là\n")
    }

    @Test func anExtensionsSRTOrWebVTTFileIsReadLineByLine() {
        let srt = "1\r\n00:00:02,500 --> 00:00:04,000\r\nPremière\r\nsuite\r\n\r\n2\r\n01:00:00,000 --> 01:00:01,250\r\nSeconde\r\n"
        #expect(WebVTT.lines(ofFile: srt) == [SubtitleLine(start: 2.5, end: 4, text: "Première\nsuite"),
                                              SubtitleLine(start: 3600, end: 3601.25, text: "Seconde")])
        #expect(WebVTT.lines(ofFile: "WEBVTT\n\n00:05.000 --> 00:06.000 align:center\nCourt\n") == [SubtitleLine(start: 5, end: 6, text: "Court")])
        #expect(WebVTT.lines(ofFile: "pas un sous-titre").isEmpty)
    }

    @Test func aFileWithBlankLinesThatHoldSpacesOrNoneAtAllGivesEveryLine() {
        let spaces = "1\n00:00:01,000 --> 00:00:02,000\nUn\n \n2\n00:00:03,000 --> 00:00:04,000\nDeux\n\t\n3\n00:00:05,000 --> 00:00:06,000\nTrois"
        #expect(WebVTT.lines(ofFile: spaces).map(\.text) == ["Un", "Deux", "Trois"])
        let packed = "1\n00:00:01,000 --> 00:00:02,000\nUn\nsuite\n2\n00:00:03,000 --> 00:00:04,000\nDeux"
        #expect(WebVTT.lines(ofFile: packed).map(\.text) == ["Un\nsuite", "Deux"])
    }

    @Test func theSubtitlePlaylistsCoverTheFilmInMinutes() {
        let playlist = HLSSubtitles.playlist(duration: 150)
        #expect(playlist.contains("#EXTINF:60.000,\nsubtitles0.vtt\n#EXTINF:60.000,\nsubtitles1.vtt\n#EXTINF:30.000,\nsubtitles2.vtt\n#EXT-X-ENDLIST"))
        #expect(playlist.contains("#EXT-X-PLAYLIST-TYPE:VOD"))
        #expect(HLSSubtitles.segmentIndex("subtitles2.vtt") == 2)
        #expect(HLSSubtitles.segmentIndex("segment2.m4s") == nil)
        let master = HLSSubtitles.master(videoPlaylist: "index.m3u8", name: "Français \"forcé\"", language: "fre")
        #expect(master.contains("TYPE=SUBTITLES,GROUP-ID=\"subtitles\",NAME=\"Français 'forcé'\",LANGUAGE=\"fre\",DEFAULT=YES,AUTOSELECT=YES,FORCED=NO,URI=\"subtitles.m3u8\""))
        #expect(master.hasSuffix("SUBTITLES=\"subtitles\"\nindex.m3u8\n"))
        let named = HLSSubtitles.master(videoPlaylist: "index.m3u8", name: "fr", language: nil, codecs: "hvc1.2.4.L120.90,mp4a.40.2")
        #expect(named.contains("#EXT-X-STREAM-INF:BANDWIDTH=8000000,CODECS=\"hvc1.2.4.L120.90,mp4a.40.2\",SUBTITLES=\"subtitles\"\n"))
        let lines = [SubtitleLine(start: 58, end: 62, text: "à cheval"), SubtitleLine(start: 70, end: 72, text: "après")]
        #expect(HLSSubtitles.lines(lines, inSegment: 0).map(\.text) == ["à cheval"])
        #expect(HLSSubtitles.lines(lines, inSegment: 1).map(\.text) == ["à cheval", "après"], "a line on screen across two minutes is in both")
    }
}
