import Testing
@testable import Plaid

struct StreamRankerTests {
    @Test func ranksInstantThenQuality() {
        let ranked = StreamRanker.rank([
            stream("Source A", "1080p", url: "https://a"),
            stream("[RD+] Source A", "720p", url: "https://b"),
            stream("[RD+] Source A", "2160p", url: "https://c"),
            stream("[RD+] Source A", "1080p", url: "https://d"),
        ])
        #expect(ranked.map(\.url) == ["https://c", "https://d", "https://b", "https://a"])
    }

    @Test func capsQualityToDisplay() {
        let ranked = StreamRanker.rank([
            stream("[RD+]", "2160p", url: "https://uhd"),
            stream("[RD+]", "1080p", url: "https://fhd"),
        ], device: DeviceCapabilities(maxQuality: .fullHD, decodesHEVC: true))
        #expect(ranked.first?.url == "https://fhd")
    }

    @Test func avoidsHEVCWhenTheDeviceCannotDecodeIt() {
        let streams = [
            stream("4K", "Movie.2160p.HEVC.mkv", url: "https://hevc4k"),
            stream("1080p", "Movie.1080p.x265.mkv", url: "https://hevc"),
            stream("1080p", "Movie.1080p.H.264.mkv", url: "https://avc"),
        ]
        let appleTVHD = DeviceCapabilities(maxQuality: .fullHD, decodesHEVC: false)
        #expect(StreamRanker.rank(streams, device: appleTVHD).map(\.url) == ["https://avc", "https://hevc", "https://hevc4k"])
        #expect(StreamRanker.rank(streams, device: .all).first?.url == "https://hevc4k")
        // « Lecture » does not try what cannot play; with nothing else, it has no candidate at all.
        #expect(StreamRanker.playbackCandidates(streams, device: appleTVHD).map(\.url) == ["https://avc"])
        #expect(StreamRanker.playbackCandidates(Array(streams.filter(\.isHEVC)), device: appleTVHD).isEmpty)
        #expect(StreamRanker.playbackCandidates(streams, device: .all).count == 3)
    }

    @Test func dedupesAndPushesUnplayableLast() {
        let ranked = StreamRanker.rank([
            stream("[RD+]", "2160p", url: nil, infoHash: "h"),
            stream("A", "720p", url: "https://same"),
            stream("B", "720p", url: "https://same"),
        ])
        #expect(ranked.count == 2)
        #expect(ranked.last?.infoHash == "h")
    }

    @Test func candidatesArePlayableAndLimited() {
        let streams = (0..<5).map { stream("[RD+]", "1080p", url: "https://\($0)") } + [stream("T", url: nil, infoHash: "h")]
        let candidates = StreamRanker.playbackCandidates(streams)
        #expect(candidates.count == 3)
        #expect(candidates.allSatisfy { $0.isPlayable })
        #expect(candidates.first?.url == "https://0")
    }

    @Test func cinemaRecordingsAnd3DSinkBelowRealReleases() {
        let ranked = StreamRanker.rank([
            stream("[RD+] T", "Movie 2024 1080p HDTS x264", url: "https://cam"),
            stream("[RD+] T", "Movie 2024 1080p 3D Half SBS BluRay", url: "https://3d"),
            stream("[RD+] T", "Movie 2024 720p BluRay x264", url: "https://bluray"),
        ])
        #expect(ranked.map(\.url) == ["https://bluray", "https://cam", "https://3d"])
    }

    /// The resumed episode opened a Turkish and English file while the profile asks for French.
    @Test func preferredAudioLanguageComesBeforeSpeedAndQuality() {
        let streams = [
            stream("[RD+] 4K", "Show.S01E05.2160p.WEB.TUR.ENG.x264", url: "https://tr-en"),
            stream("[RD+] 1080p", "Show.S01E05.1080p.WEB.x264", url: "https://untagged"),
            stream("720p", "Show.S01E05.MULTi.VFF.720p.WEB.x264", url: "https://vff"),
            stream("[RD+] 1080p", "Show.S01E05.VOSTFR.1080p.WEB.x264", url: "https://vostfr"),
        ]
        let french = StreamRanker.rank(streams, audioLanguage: "fr").map(\.url)
        // Named French first, then untagged (unknown audio), then files naming only other languages.
        // VOSTFR names French subtitles, not a French voice.
        #expect(french.first == "https://vff")
        #expect(french.firstIndex(of: "https://untagged")! < french.firstIndex(of: "https://tr-en")!)
        #expect(french.firstIndex(of: "https://untagged")! < french.firstIndex(of: "https://vostfr")!)
        #expect(StreamRanker.playbackCandidates(streams, audioLanguage: "fr").first?.url == "https://vff")
        // English speakers get the English file; without a language the old order stands (quality, then speed).
        #expect(StreamRanker.rank(streams, audioLanguage: "en").first?.url == "https://tr-en")
        #expect(StreamRanker.rank(streams).first?.url == "https://tr-en")
    }

    @Test func languageNeverBeatsPlayabilityOrDecoding() {
        let appleTVHD = DeviceCapabilities(maxQuality: .fullHD, decodesHEVC: false)
        let ranked = StreamRanker.rank([
            stream("T", "Show.VFF.1080p.x265", url: "https://vff-hevc"),
            stream("T", "Show.VFF.1080p", url: nil, infoHash: "h"),
            stream("T", "Show.ENG.1080p.x264", url: "https://eng-avc"),
        ], device: appleTVHD, audioLanguage: "fr")
        #expect(ranked.first?.url == "https://eng-avc")
    }
}
