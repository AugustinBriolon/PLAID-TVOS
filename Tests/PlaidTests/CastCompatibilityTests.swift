import Testing
@testable import Plaid

struct CastCompatibilityTests {
    private let tracks = [
        CastCompatibility.AudioTrack(id: 1, codec: "a52 ", language: "fre"),
        CastCompatibility.AudioTrack(id: 2, codec: "trhd", language: "eng"),
        CastCompatibility.AudioTrack(id: 3, codec: "eac3", language: "eng"),
    ]

    @Test func aChosenTrackThePhoneCanConvertIsKept() {
        #expect(CastCompatibility.audioTrack(chosen: 1, among: tracks) == 1)
        #expect(CastCompatibility.audioTrack(chosen: 3, among: tracks) == 3)
    }

    @Test func trueHDGivesWayToATrackOfTheSameLanguageElseTheFirstConvertible() {
        #expect(CastCompatibility.audioTrack(chosen: 2, among: tracks) == 3)
        #expect(CastCompatibility.audioTrack(chosen: 2, among: Array(tracks.prefix(2))) == 1)
    }

    @Test func theFilmsDefaultIsJudgedWhenNothingWasChosen() {
        let trueHDFirst = [tracks[1], tracks[0]]
        #expect(CastCompatibility.audioTrack(chosen: nil, among: trueHDFirst) == 1)
        #expect(CastCompatibility.audioTrack(chosen: nil, among: tracks) == nil)
    }

    @Test func aFilmWithTrueHDOnlyKeepsItsTrack() {
        #expect(CastCompatibility.audioTrack(chosen: 2, among: [tracks[1]]) == 2)
    }

    @Test func libVLCKeepsThePictureOfH264Only() {
        #expect(CastCompatibility.libVLCCastKeepsPicture(videoCodec: "h264"))
        #expect(!CastCompatibility.libVLCCastKeepsPicture(videoCodec: "hevc"))
    }

    @Test func theNoticeNamesTheDeviceAndTheFormat() {
        #expect(CastCompatibility.pictureRefusedNotice(device: "Salon", videoCodec: "hevc", height: 2160)
                == "« Salon » ne peut pas afficher cette vidéo (HEVC 4K). Choisissez une source 1080p, ou regardez ici.")
    }
}
