import Foundation
import Testing
@testable import Plaid

struct AddonManifestTests {
    private func decode(_ json: String) throws -> AddonManifest {
        try JSONDecoder().decode(AddonManifest.self, from: Data(json.utf8))
    }

    @Test func bareAndObjectResourcesAreRead() throws {
        let manifest = try decode(#"""
        {"id":"x","resources":["catalog",{"name":"stream","types":["series"],"idPrefixes":["kitsu:"]}],
         "types":["movie","series"],"idPrefixes":["tt"]}
        """#)
        #expect(manifest.serves("catalog", type: "movie", id: "tt1"))
        // The stream resource's own lists win over the manifest's.
        #expect(manifest.serves("stream", type: "series", id: "kitsu:42:1"))
        #expect(!manifest.serves("stream", type: "series", id: "tt0903747:1:1"))
        #expect(!manifest.serves("stream", type: "movie", id: "kitsu:1"))
        #expect(!manifest.serves("subtitles", type: "movie", id: "tt1"))
    }

    @Test func missingListsMeanAny() throws {
        let manifest = try decode(#"{"resources":["stream"]}"#)
        #expect(manifest.serves("stream", type: "movie", id: "tt1"))
        #expect(try decode(#"{"resources":["stream"],"idPrefixes":[]}"#).serves("stream", type: "tv", id: "abc"))
    }
}

struct BingeGroupTests {
    private func stream(_ url: String, group: String?, name: String = "1080p") -> StreamItem {
        StreamItem(name: name, url: url, behaviorHints: StreamBehaviorHints(bingeGroup: group))
    }

    @Test func theNextEpisodeKeepsTheReleaseGroupThatWasPlaying() {
        let best = stream("https://a/1.mkv", group: "other", name: "2160p")
        let sameGroup = stream("https://a/2.mkv", group: "vff-1080p")
        let streams = [best, sameGroup]
        let candidates = StreamRanker.playbackCandidates(streams)
        #expect(candidates.first == best)
        #expect(StreamRanker.continuing(candidates, from: streams, bingeGroup: "vff-1080p").first == sameGroup)
        #expect(StreamRanker.continuing(candidates, from: streams, bingeGroup: "vff-1080p").count == 2)
    }

    @Test func noGroupOrNoMatchKeepsTheRanking() {
        let streams = [stream("https://a/1.mkv", group: "x"), stream("https://a/2.mkv", group: nil)]
        let candidates = StreamRanker.playbackCandidates(streams)
        #expect(StreamRanker.continuing(candidates, from: streams, bingeGroup: nil) == candidates)
        #expect(StreamRanker.continuing(candidates, from: streams, bingeGroup: "y") == candidates)
    }
}
