#if DEBUG
import Foundation

/// `-plaidDebugSources worst|few|one`: sources to check the picker's layout without an extension. Debug builds only.
enum SourceFixtures {
    /// A title that wraps on three lines in the sidebar.
    static let longTitle = "Le Seigneur des anneaux : La Communauté de l’anneau — Version longue extraordinairement détaillée"

    static var requested: String? { UserDefaults.standard.string(forKey: "plaidDebugSources") }

    static func streams(_ kind: String) -> [StreamItem] {
        switch kind {
        case "one": [make(0)]
        case "few": (0..<4).map(make)
        case "long": (0..<40).map { make($0 * releases.count) }
        default: (0..<40).map(make) + [notice]
        }
    }

    private static let releases = [
        "The.Lord.Of.The.Rings.The.Fellowship.Of.The.Ring.EXTENDED.2001.2160p.UHD.BluRay.REMUX.DV.HDR10Plus.HEVC.TrueHD.Atmos.7.1.MULTI.VFF.VFQ.VFI.ENG.SPA.ITA.GER.JPN-WEIRDLONGGROUPNAME-NoTag",
        "Movie 2014 1080p WEB-DL DDP5.1 H264-GRP",
        "Some.Show.S02.COMPLETE.2160p.AMZN.WEB-DL.DDP5.1.Atmos.HDR.HEVC-FLUX",
        "Movie.2014.720p.HDTV.x264-LOL",
        "Movie.2014.1080p.BluRay.x265.10bit.AAC.5.1.MULTi.FRENCH-NTb",
        "Movie.2014.CAM.XviD-GRP",
    ]
    private static let sizes = ["62.4 GB", "4.1 GB", "310 GB", "1.2 GB", "18.9 GB", "700 MB"]

    private static func make(_ index: Int) -> StreamItem {
        let release = releases[index % releases.count]
        let size = sizes[index % sizes.count]
        return StreamItem(
            name: "Extension de test\n\(["4k DV | HDR", "1080p", "4k HDR", "720p", "1080p", "CAM"][index % 6])",
            title: "\(release)\n👤 \(index * 7 % 400) 💾 \(size) ⚙️ Fournisseur\(index)\nMulti Subs / 🇬🇧 / 🇫🇷",
            url: "https://example.invalid/\(index).mkv",
            behaviorHints: StreamBehaviorHints(filename: release + ".mkv")
        )
    }

    private static let notice = StreamItem(name: "Information", title: "Ajoutez une clé de service dans la configuration de votre extension pour voir plus de sources.")
}
#endif
