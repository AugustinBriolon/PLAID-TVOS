import Foundation
import Testing
@testable import Plaid

/// Real labels collected from public extensions (Torrentio, Peerflix) on films, series, anime and documentaries.
/// Each case stands for a family of sources the picker has to put into words.
struct ReleaseInfoTests {
    private func release(_ name: String, _ details: String, file: String? = nil) -> ReleaseInfo {
        StreamItem(name: name, title: details, behaviorHints: StreamBehaviorHints(filename: file)).release
    }

    @Test func readsAFullUHDRemux() {
        let info = release(
            "Torrentio\n4k DV",
            "The Dark Knight 2008 UHD BluRay 2160p TrueHD 5 1 DV HEVC HYBRID REMUX-FraMeSToR\n👤 68 💾 53.75 GB ⚙️ 1337x",
            file: "The.Dark.Knight.2008.UHD.BluRay.2160p.TrueHD.5.1.DV.HEVC.HYBRID.REMUX-FraMeSToR.mkv"
        )
        #expect(info.resolution == .uhd)
        #expect(info.dynamicRange == .dolbyVision)
        #expect(info.origin == .remux)
        #expect(info.audioCodec == .trueHD)
        #expect(info.channels == "5.1")
        #expect(info.videoCodec == .hevc)
        #expect(info.sizeBytes == 53_750_000_000)
        #expect(info.peers == 68)
        #expect(info.tracker == "1337x")
        #expect(info.releaseGroup == "FraMeSToR")
        #expect(info.pack == nil)
    }

    @Test func readsFrenchMultiAudio() {
        let info = release(
            "Torrentio\n4k HDR",
            "Oppenheimer (2023) IMAX MULTi VFF 2160p 10bit 4KLight HDR BluRay DDP 5.1 x265-QTZ\n👤 55 💾 9.11 GB ⚙️ EXT\nMulti Audio / 🇫🇷"
        )
        #expect(info.dynamicRange == .hdr10)
        #expect(info.origin == .bluRay)
        #expect(info.editions == [.imax])
        #expect(info.audioCodec == .eac3)
        #expect(info.audioLanguages.contains("fr"))
        #expect(info.frenchVariant == "VFF")
        #expect(info.isMultiAudio)
        #expect(info.is10Bit)
        #expect(info.releaseGroup == "QTZ")
    }

    @Test func vostfrIsSubtitlesNotFrenchAudio() {
        let info = release("Torrentio\nBDRip", "Oppenheimer.2023.FANSUB.VOSTFR.BDRip.H264\n👤 14 💾 1.28 GB ⚙️ Torrent9\n🇫🇷")
        #expect(info.subtitles == .french)
        #expect(!info.audioLanguages.contains("fr"))

        let dubbed = release(
            "Torrentio\n1080p",
            "[Trix] Spirited Away (2001) [Dual Audio] [Multi Subs] (BD 1080p AV1) - Le Voyage de Chihiro VF-VOSTFR\n👤 62 💾 1.92 GB ⚙️ NyaaSi\nDubbed / Multi Subs / Dual Audio / 🇫🇷"
        )
        #expect(dubbed.audioLanguages.contains("fr"))
        #expect(dubbed.isMultiAudio)
        #expect(dubbed.videoCodec == .av1)
    }

    @Test func readsQuebecFrenchAndFlagOrder() {
        let info = release(
            "Torrentio\n1080p",
            "The Dark Knight 2008 Bonus BR EAC3 VFQ ENG 1080p x265 10Bits T0M\n👤 2 💾 4.87 GB ⚙️ 1337x\n🇬🇧 / 🇫🇷"
        )
        #expect(info.frenchVariant == "VFQ")
        #expect(info.audioLanguages == ["en", "fr"])
    }

    @Test func seasonPackKeepsTheEpisodeFile() {
        let info = release(
            "Torrentio\n4k",
            "Breaking Bad S01 AMZN 2160p\nBreaking.Bad.S01E01.Pilot.2160p.AMZN.WEB-DL.DTS-HD.MA.5.1.SDR.HEVC.mkv\n👤 4 💾 12.42 GB ⚙️ EXT\n🇬🇧 / 🇷🇺"
        )
        #expect(info.pack == .season(1))
        #expect(info.origin == .web)
        #expect(info.streamingService == "Prime Video")
        #expect(info.audioCodec == .dtsHDMA)
        #expect(info.dynamicRange == .sdr)
        #expect(info.audioLanguages == ["en", "ru"])
        #expect(info.fileName == "Breaking.Bad.S01E01.Pilot.2160p.AMZN.WEB-DL.DTS-HD.MA.5.1.SDR.HEVC.mkv")
        #expect(info.releaseName == "Breaking Bad S01 AMZN 2160p")
    }

    @Test func completeSeriesAndCollections() {
        let series = release(
            "Torrentio\n4k",
            "Breaking Bad COMPLETE S01-S05 2160p WEB-DL Rus Ukr Eng DTS-HD MA5.1 x264-TrollUHD [RiCK]\nBreaking.Bad.S01.2160p.WEBRip.DTS-HD.MA5.1.x264-TrollUHD/Breaking.Bad.S01E01.2160p.WEBRip.DTS-HD.MA5.1.x264-TrollUHD.mkv\n👤 35 💾 50.81 GB ⚙️ 1337x\n🇬🇧 / 🇷🇺 / 🇺🇦"
        )
        #expect(series.pack == .completeSeries)
        #expect(series.channels == "5.1")
        #expect(series.audioLanguages == ["en", "ru", "uk"])
        #expect(series.fileName == "Breaking.Bad.S01E01.2160p.WEBRip.DTS-HD.MA5.1.x264-TrollUHD.mkv")

        let films = release(
            "Torrentio\n720p",
            "Batman Collection (8 Films) 1989-2016 720p BluRay x264 Ganool\nThe Dark Knight 2008 720p BluRay x264 Ganool.mkv\n👤 9 💾 1.2 GB ⚙️ 1337x"
        )
        #expect(films.pack == .collection)
        #expect(films.resolution == .hd720)

        let trilogy = release(
            "Torrentio\n4k",
            "The Lord of the Rings - Complete Extended Trilogy [NVEnc H265 4K 2160p][AAC 6Ch][English Subs]\n1 The Lord of the Rings - The Fellowship of the Ring (2001) Extended Cut.mp4\n👤 2 💾 5.86 GB ⚙️ 1337x"
        )
        #expect(trilogy.pack == .collection)
        #expect(trilogy.channels == "5.1")
        #expect(trilogy.subtitles == .some)
    }

    @Test func flagsCinemaRecordingsUpscalesAnd3D() {
        let cam = release("Torrentio\nTeleSync", "The Dark Knight (2008) PreVaiL TS KvCD (Ginga Ninja)\n👤 0 💾 817.81 MB ⚙️ ThePirateBay")
        #expect(cam.origin == .cam)
        #expect(cam.sizeBytes == 817_810_000)

        let upscale = release(
            "Torrentio\n4320p HDR",
            "The Dark Knight (2008) 4320p HDR Ai Upscale 5.1 + 2.0 RiffTrax MultiSubs -Mesc\n👤 4 💾 39.82 GB ⚙️ ThePirateBay\nMulti Subs"
        )
        #expect(upscale.resolution == .uhd)
        #expect(upscale.isUpscaled)
        #expect(upscale.subtitles == .some)

        let threeD = release(
            "Torrentio\n4k 3D SBS",
            "Avatar.2009.Extended.Cut.3D.Half.SBS.2160p.Ai-Upscaled.HEVC.DTS-HD.MA.5.1-RIFE.4.25v2-90fps\n👤 4 💾 42.43 GB ⚙️ BestTorrents"
        )
        #expect(threeD.is3D)
        #expect(threeD.editions == [.extended])
    }

    @Test func atmosAndHDR10Plus() {
        let info = release(
            "Torrentio\n4k DV | HDR10+",
            "Oppenheimer.2023.2160p.PROPER.IMAX.HYBRID.UHD.REMUX.DV.HDR10+.TrueHD.7.1.Atmos-jennaortegaUHD\n👤 19 💾 117.89 GB ⚙️ EXT"
        )
        #expect(info.dynamicRange == .dolbyVision)
        #expect(info.hasAtmos)
        #expect(info.channels == "7.1")
        #expect(release("T\n4k HDR10+", "Movie 2160p HDR10+ x265").dynamicRange == .hdr10Plus)
    }

    @Test func readsPeerflixBracketFormat() {
        let info = release(
            "Peerflix 4K",
            "El Caballero Oscuro [4K Remux][2160p][HDR][AC3 5.1 Castellano DTS 5.1-Ingles+Subs][ES-EN]\nEl Caballero Oscuro 4K2160.www.newpct1.com.mkv\n🇪🇸\n  👤 6 💾 54.80 GB 🌐 Peerflix"
        )
        #expect(info.resolution == .uhd)
        #expect(info.origin == .remux)
        #expect(info.audioLanguages == ["es", "en"])
        #expect(info.subtitles == .some)
        #expect(info.sizeBytes == 54_800_000_000)
        #expect(info.peers == 6)
        #expect(info.pack == nil)
    }

    @Test func avoidsCommonFalsePositives() {
        // A 5.1 GB file is not a 5.1 mix, ".ts" is not TeleSync, "Mad Max" is not an HBO Max release.
        let sized = release("Torrentio\n1080p", "Movie.2020.1080p.BluRay.x264\n👤 3 💾 5.1 GB ⚙️ YTS")
        #expect(sized.channels == nil)
        #expect(sized.sizeBytes == 5_100_000_000)
        #expect(release("A", "Movie.2020.1080p.WEB.ts").origin == .web)
        #expect(release("A", "Mad Max Fury Road 2015 1080p BluRay").streamingService == nil)
        #expect(release("A", "Movie 2001 Season 1 0 x264").channels == nil)
        #expect(release("A", "Pulp Fiction 1994 HDRip").dynamicRange == nil)
    }

    @Test func prefersTheExtensionVideoSize() {
        let stream = StreamItem(
            name: "Torrentio\n4k",
            title: "Show S01 2160p\nShow.S01E01.2160p.mkv\n👤 4 💾 40 GB ⚙️ EXT",
            behaviorHints: StreamBehaviorHints(videoSize: 4_200_000_000)
        )
        #expect(stream.release.sizeBytes == 4_200_000_000)
    }
}

struct SourcePresentationTests {
    private func row(_ name: String, _ details: String, decodesHEVC: Bool = true) -> SourcePresentation {
        let stream = StreamItem(name: name, title: details, url: "https://cdn.test/x.mkv")
        return SourcePresentation(stream: stream, release: stream.release, decodesHEVC: decodesHEVC)
    }

    @Test func describesWhatDiffersNotTheTitle() {
        let presented = row(
            "Torrentio\n4k DV",
            "The Dark Knight 2008 UHD BluRay 2160p TrueHD 5 1 DV HEVC HYBRID REMUX-FraMeSToR\n👤 68 💾 53.75 GB ⚙️ 1337x\n🇬🇧"
        )
        #expect(presented.resolutionLabel == "4K")
        #expect(presented.rangeLabel == "Dolby Vision")
        #expect(presented.tone == .dolbyVision)
        #expect(presented.headline == "Remux Blu-ray")
        #expect(presented.specs.map(\.text) == ["TrueHD 5.1", "Anglais"])
        #expect(presented.availability == "68 pairs")
        #expect(!presented.headline.contains("Dark Knight"))
    }

    @Test func packsAndServicesReadAsWords() {
        let presented = row(
            "Torrentio\n4k",
            "Breaking Bad S01 AMZN 2160p\nBreaking.Bad.S01E01.Pilot.2160p.AMZN.WEB-DL.DTS-HD.MA.5.1.SDR.HEVC.mkv\n👤 4 💾 12.42 GB ⚙️ EXT"
        )
        #expect(presented.headline == "Saison 1 complète · Web · Prime Video")
        #expect(presented.isPackSize)
        #expect(presented.details.contains(SourcePresentation.Detail(label: "Vidéo", value: "HEVC")))
    }

    @Test func frenchComesFirstAndLongListsCollapse() {
        var info = ReleaseInfo(name: nil, details: "x")
        info.audioLanguages = ["en", "it", "fr", "es"]
        info.frenchVariant = "VFQ"
        #expect(SourcePresentation.languageText(info) == "Français (Québec) · Anglais +2")
        info.audioLanguages = []
        info.isMultiAudio = true
        #expect(SourcePresentation.languageText(info) == "Multilingue")
    }

    @Test func audioReadsLikeABoxSpec() {
        var info = ReleaseInfo(name: nil, details: "x")
        info.hasAtmos = true
        info.audioCodec = .trueHD
        info.channels = "7.1"
        #expect(SourcePresentation.audioText(info) == "Atmos · TrueHD 7.1")
        info = ReleaseInfo(name: nil, details: "x")
        info.audioCodec = .aac
        info.channels = "2.0"
        #expect(SourcePresentation.audioText(info) == "AAC stéréo")
        info.audioCodec = nil
        info.channels = "5.1"
        #expect(SourcePresentation.audioText(info) == "Son 5.1")
    }

    @Test func warnsAboutWhatWillDisappoint() {
        let cam = row("Torrentio\nTeleSync", "Movie (2024) HDTS x264\n👤 3 💾 1 GB ⚙️ X")
        #expect(cam.headline == "Filmé en salle")
        #expect(cam.warnings == ["Qualité caméra"])
        let hevc = row("Torrentio\n4k", "Movie 2160p WEB-DL x265", decodesHEVC: false)
        #expect(hevc.warnings == ["HEVC non pris en charge par cet appareil"])
    }

    @Test func fallsBackToTheExtensionName() {
        #expect(row("[RD+] Torrentio", "Pulp Fiction (1994)").headline == "Torrentio")
        #expect(row("[RD+] Torrentio", "Pulp Fiction (1994)").resolutionLabel == "—")
    }
}
