import Foundation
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
        #expect(CastCompatibility.pictureRefusedNotice(device: "Salon", format: CastMedia(codec: .hevc, height: 2160).label)
                == "« Salon » ne peut pas afficher cette vidéo (4K HEVC). Choisissez une source compatible, ou regardez ici.")
    }
}

struct CastDeviceProfileTests {
    private let uhdHEVC = CastMedia(codec: .hevc, height: 2160)
    private let fullHDH264 = CastMedia(codec: .h264, height: 1080)

    @Test func aModelThatTellsItAllGivesCertainVerdicts() {
        let ultra = CastDeviceProfile.forModel("Chromecast Ultra")
        #expect(ultra.verdict(uhdHEVC) == .plays)
        let hub = CastDeviceProfile.forModel("Google Nest Hub")
        #expect(hub.verdict(fullHDH264) == .cannot)
    }

    @Test func aSharedModelNameLeaves4KHEVCOpenAnd1080pH264Certain() {
        let chromecast = CastDeviceProfile.forModel("Chromecast")
        #expect(chromecast.verdict(fullHDH264) == .plays)
        #expect(chromecast.verdict(uhdHEVC) == .mayPlay)
        #expect(chromecast.verdict(CastMedia(codec: .av1, height: 1080)) == .cannot)
    }

    @Test func aRefusalSettlesItForThatDevice() {
        var chromecast = CastDeviceProfile.forModel("Chromecast")
        chromecast.learn(refused: uhdHEVC)
        #expect(chromecast.verdict(uhdHEVC) == .cannot)
        #expect(chromecast.verdict(CastMedia(codec: .hevc, height: 1080)) == .cannot, "the codec was the reason")
        #expect(chromecast.verdict(CastMedia(codec: .h264, height: 2160)) == .mayPlay)
    }

    @Test func aFilmPlayedSettlesItTheOtherWay() {
        var chromecast = CastDeviceProfile.forModel("Chromecast")
        chromecast.learn(played: uhdHEVC)
        #expect(chromecast.verdict(uhdHEVC) == .plays)
        #expect(chromecast.verdict(CastMedia(codec: .h264, height: 2160)) == .plays)
    }

    @Test func aSourceThatSaysNothingIsNotRefused() {
        #expect(CastDeviceProfile.forModel("Chromecast").verdict(CastMedia(codec: nil, height: nil)) == .plays)
    }

    @Test func theNoteSaysWhatAndWhy() {
        let chromecast = CastDeviceProfile.forModel("Chromecast")
        #expect(chromecast.note(for: uhdHEVC).text == "4K HEVC selon le modèle")
        var old = chromecast
        old.learn(refused: uhdHEVC)
        #expect(old.note(for: uhdHEVC).text == "Ne lit pas 4K HEVC")
        let hub = CastDeviceProfile.forModel("Google Nest Hub")
        #expect(hub.note(for: fullHDH264).text == "Ne lit pas 1080p H.264 · max 720p")
        #expect(chromecast.note(for: CastMedia(codec: .h264, height: 1080, hasConvertibleSound: false)).text
                == "1080p H.264 · compatible · sans son (TrueHD)")
    }

    @Test func theLimitsReadAsASentence() {
        var old = CastDeviceProfile.forModel("Chromecast")
        old.learn(refused: uhdHEVC)
        #expect(old.limits == "jusqu'au 1080p, en H.264", "what it surely plays, not a guess")
        #expect(CastDeviceProfile.forModel("Google Nest Hub").limits == "jusqu'au 720p, en H.264 ou VP9")
    }

    @Test func aSourceIsReadFromItsName() {
        let release = ReleaseInfo(name: "Torrentio\n4k", details: "Film.2024.2160p.WEB-DL.DDP5.1.HEVC-GRP")
        #expect(CastMedia(release: release) == CastMedia(codec: .hevc, height: 2160))
    }
}

struct CastDeviceMemoryTests {
    @Test func aDeviceKeepsWhatItTurnedOutToPlay() throws {
        let defaults = try #require(UserDefaults(suiteName: "cast-memory-\(UUID())"))
        let memory = CastDeviceMemory(defaults: defaults)
        let film = CastMedia(codec: .hevc, height: 2160)
        #expect(memory.profile(id: "a1", model: "Chromecast").verdict(film) == .mayPlay)
        memory.learn(id: "a1", name: "Chambre", model: "Chromecast", media: film, played: false)
        #expect(CastDeviceMemory(defaults: defaults).profile(id: "a1", model: "Chromecast").verdict(film) == .cannot)
        #expect(memory.profile(id: "b2", model: "Chromecast").verdict(film) == .mayPlay, "another device is not that one")
        memory.learn(id: "b2", name: "Salon", model: "Chromecast", media: film, played: true)
        #expect(memory.devices.map(\.name) == ["Salon", "Chambre"])
    }
}

struct CompatibleSourceTests {
    @Test func theBestRankedSourceTheDeviceSurelyPlaysIsOffered() {
        let streams = [
            StreamItem(name: "A\n4k", description: "Film.2024.2160p.HEVC.TrueHD", url: "https://a.example/1"),
            StreamItem(name: "B\n1080p", description: "Film.2024.1080p.x265.AAC", url: "https://a.example/2"),
            StreamItem(name: "C\n1080p", description: "Film.2024.1080p.x264.DDP5.1", url: "https://a.example/3"),
        ]
        let ranked = streams.map { (stream: $0, release: $0.release) }
        var old = CastDeviceProfile.forModel("Chromecast")
        old.learn(refused: CastMedia(codec: .hevc, height: 2160))
        #expect(old.compatibleSource(in: ranked, excluding: "https://a.example/1")?.url == "https://a.example/3")
        #expect(CastDeviceProfile.forModel("Chromecast Ultra").compatibleSource(in: ranked, excluding: "https://a.example/1")?.url
                == "https://a.example/2")
    }
}
