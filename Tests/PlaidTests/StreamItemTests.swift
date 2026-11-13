import Foundation
import Testing
@testable import Plaid

struct StreamItemTests {
    @Test(arguments: [
        ("[RD+] Source A", true),
        ("[AD] Source A", true),
        ("Comet ⚡", true),
        ("Real-Debrid Lumio", true),
        ("HEADSHOT ADVENTURE PMX", false),
        ("Source A 1080p", false),
    ])
    func detectsInstantSourcesWithoutFalsePositives(name: String, expected: Bool) {
        #expect(stream(name).isInstant == expected)
    }

    @Test(arguments: [
        ("Movie.2160p.WEB", StreamQuality.uhd),
        ("Movie 4K HDR", .uhd),
        ("Movie.1080p.BluRay", .fullHD),
        ("Movie.720p", .hd720),
        ("Movie DVDRip", .sd),
    ])
    func parsesQuality(title: String, expected: StreamQuality) {
        #expect(stream("Extension", title).quality == expected)
    }

    @Test func dvdRipIsNotDolbyVision() {
        #expect(stream("Extension", "Movie.DVDRip.x264").hdrBadge == nil)
        #expect(stream("Extension", "Movie.2160p.DV.HDR").hdrBadge == "Dolby Vision")
        #expect(stream("Extension", "Movie.2160p.HDR10+").hdrBadge == "HDR10+")
    }

    @Test func idIsStableAndSourceBased() {
        let torrent = stream("A", url: nil, infoHash: "abc")
        #expect(torrent.id == torrent.id)
        #expect(torrent.id == "abc:0")
        #expect(stream("A").id == "https://cdn/x.mp4")
    }

    @Test func onlyHTTPLinksArePlayable() {
        #expect(stream("A").isPlayable)
        let torrent = stream("A", url: nil, infoHash: "abc")
        #expect(!torrent.isPlayable)
        #expect(torrent.unplayableReason == "Type de source non pris en charge sur Apple TV")
        #expect(!stream("A", url: "magnet:?xt=urn").isPlayable)
    }

    @Test func readsDetailsFromDescriptionField() throws {
        let json = #"{"name":"[RD+] Source A","description":"Movie.1080p.mkv\n💾 2.4 GB 👤 52","url":"https://x"}"#
        let item = try JSONDecoder().decode(StreamItem.self, from: Data(json.utf8))
        #expect(item.quality == .fullHD)
        #expect(item.sizeInfo == "2.4 GB")
        #expect(item.seedersInfo == "52")
        #expect(!item.isHEVC)
        #expect(stream("A", "Movie.2160p.WEB.H265-POKE.mkv").isHEVC)
        #expect(item.providerName == "Source A")
        #expect(item.parsedTitle == "Movie.1080p.mkv")
    }

    @Test func detectsExtensionFilterNoticesSeparatelyFromTorrents() {
        let notice = StreamItem(name: "StreamFusion", title: "2 sources mais aucune qui passe vos filtres")
        #expect(!notice.isPlayable)
        #expect(notice.isNotice)
        #expect(notice.fullDescription == "2 sources mais aucune qui passe vos filtres")
        #expect(notice.unplayableReason?.contains("Information de l’extension") == true)

        let torrent = stream("Source A", url: nil, infoHash: "deadbeef")
        #expect(!torrent.isNotice)
        #expect(!torrent.isPlayable)
    }
}
