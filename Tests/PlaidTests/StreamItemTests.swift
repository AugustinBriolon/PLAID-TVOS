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
        #expect(stream("Extension", "Movie.DVDRip.x264").release.dynamicRange != .dolbyVision)
        #expect(stream("Extension", "Movie.2160p.DV.HDR").release.dynamicRange == .dolbyVision)
        #expect(stream("Extension", "Movie.2160p.HDR10+").release.dynamicRange == .hdr10Plus)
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
        #expect(item.release.sizeBytes == 2_400_000_000)
        #expect(item.sizeInfo != nil)
        #expect(item.release.peers == 52)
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

    /// Raw first-line release strings as extensions ship them — not pre-digested badges.
    @Test(arguments: [
        (
            "Dune.Part.Two.2024.2160p.BluRay.DV.Atmos.TrueHD.7.1-GROUP.mkv",
            "Dune Part Two 2024",
            "Atmos · TrueHD 7.1"
        ),
        (
            "Oppenheimer.2023.1080p.WEB-DL.DTS-HD.MA.5.1.H264-GROUP",
            "Oppenheimer 2023",
            "DTS-HD MA 5.1"
        ),
        (
            "Movie.Name.2022.720p.WEBRip.DD.5.1.x264-GROUP",
            "Movie Name 2022",
            "Dolby Digital 5.1"
        ),
        (
            "Title.2021.2160p.WEB.HDR.EAC3.Atmos.mkv",
            "Title 2021",
            "Atmos · Dolby Digital+"
        ),
        (
            "Simple.1080p.mkv",
            "Simple",
            nil as String?
        ),
        (
            "Two For The Money 2005 MULTI VFF",
            "Two For The Money 2005",
            nil as String?
        ),
        (
            "Two for the Money 2005 BOKUTOX YIFY",
            "Two for the Money 2005",
            nil as String?
        ),
    ])
    func cleansReleaseTitleAndLayersAudio(
        raw: String,
        expectedTitle: String,
        expectedAudio: String?
    ) {
        let item = stream("Extension", raw)
        #expect(item.parsedTitle == raw)
        #expect(item.displayTitle == expectedTitle)
        #expect(SourcePresentation.audioText(item.release) == expectedAudio)
        for token in ["2160p", "1080p", "720p", "Atmos", "TrueHD", "DTS-HD", "5.1", "7.1", "BluRay", "WEB", "MULTI", "VFF", "YIFY"] {
            #expect(
                !item.displayTitle.localizedCaseInsensitiveContains(token)
                    || expectedTitle.localizedCaseInsensitiveContains(token),
                "displayTitle still carries tech token \(token)"
            )
        }
    }

    @Test func displayTitleFallsBackWhenStripWouldEmpty() {
        let item = stream("Extension", "2160p.Atmos.TrueHD.7.1-GROUP.mkv")
        #expect(!item.displayTitle.isEmpty)
        #expect(SourcePresentation.audioText(item.release) == "Atmos · TrueHD 7.1")
    }

    @Test func prefersLatinSideOfBilingualDump() {
        let item = stream(
            "Torrentio",
            "Деньги на двоих / Two for the Money (2005) BDRemux | D"
        )
        #expect(item.displayTitle.localizedCaseInsensitiveContains("Two for the Money"))
        #expect(!item.displayTitle.contains("Деньги"))
    }

    @Test func languageAndProviderFromNames() {
        let item = stream("[AD download] Torrentio", "Two For The Money 2005 MULTI VFF")
        #expect(item.release.isMultiAudio)
        #expect(item.release.frenchVariant == "VFF")
        #expect(item.providerName == "Torrentio")
    }

    @Test func stripsBracketNoiseFromProvider() {
        #expect(stream("[RD+] Torrentio").providerName == "Torrentio")
        #expect(stream("⚡instant").providerName == "Source")
    }

    @Test func coversCommonAudioTokensFromTorrentioCorpus() {
        #expect(SourcePresentation.audioText(stream("T", "Film.DDP5.1.Atmos.mkv").release) == "Atmos · Dolby Digital+ 5.1")
        #expect(SourcePresentation.audioText(stream("T", "Film TrueHD 7 1 Atmos").release) == "Atmos · TrueHD 7.1")
        #expect(SourcePresentation.audioText(stream("T", "Tudo Por Dinheiro 6ch Dual").release) == "Son 5.1")
        #expect(SourcePresentation.audioText(stream("T", "Film AAC 5.1").release) == "AAC 5.1")
        let named = StreamItem(name: "Torrentio\n4k DV | HDR", title: "Movie 2024")
        #expect(named.quality == .uhd)
        #expect(named.release.dynamicRange == .dolbyVision)
    }
}

struct ProxyHeadersTests {
    @Test func refererAndUserAgentBecomeLibVLCOptions() throws {
        let json = #"""
        {"url":"https://cdn/x.m3u8","behaviorHints":{"proxyHeaders":{"request":{"Referer":"https://site/","User-Agent":"Mozilla/5.0","Cookie":"a=b"}}}}
        """#
        let stream = try JSONDecoder().decode(StreamItem.self, from: Data(json.utf8))
        #expect(stream.behaviorHints?.proxyHeaders?.playerOptions == [":http-referrer=https://site/", ":http-user-agent=Mozilla/5.0"])
        #expect(stream.behaviorHints?.proxyHeaders?.httpHeaders == ["Referer": "https://site/", "User-Agent": "Mozilla/5.0"])
    }

    @Test func aValueWithANewlineIsDropped() {
        let headers = StreamProxyHeaders(request: ["Referer": "https://a/\n:sout=#file"])
        #expect(headers.playerOptions.isEmpty)
        #expect(StreamProxyHeaders().playerOptions.isEmpty)
    }
}
