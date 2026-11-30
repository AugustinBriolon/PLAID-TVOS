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
}
