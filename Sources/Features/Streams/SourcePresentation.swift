import SwiftUI

/// One source of the picker, in plain words: what the Apple TV and iPhone rows show is decided here, once per
/// stream, so both views stay pure and say the same thing. Never repeats the film title: every source is the
/// same film, the row is about what differs (picture, sound, languages, size, availability).
struct SourcePresentation: Identifiable, Equatable, Sendable {
    /// How the resolution tile is tinted: the picture's dynamic range at a glance.
    enum Tone: Equatable, Sendable { case dolbyVision, hdr, standard }

    struct Spec: Hashable, Sendable {
        let symbol: String
        let text: String
    }

    struct Detail: Hashable, Sendable {
        let label: String
        let value: String
    }

    let stream: StreamItem
    let release: ReleaseInfo
    /// "4K", "1080p"; "—" when the extension does not say.
    let resolutionLabel: String
    /// "Dolby Vision", "HDR10", "SDR".
    let rangeLabel: String?
    let tone: Tone
    /// "Remux Blu-ray · IMAX", "Saison 1 complète · Web · Netflix".
    let headline: String
    let specs: [Spec]
    let warnings: [String]
    let sizeLabel: String?
    /// The size is the whole pack's (season, collection), not this video's.
    let isPackSize: Bool
    /// "Instantané" (cached by a debrid service) or "12 pairs".
    let availability: String?
    /// Raw labels and technical leftovers, for the focused source only.
    let details: [Detail]

    var id: String { stream.id }
    var isInstant: Bool { stream.isInstant }

    init(stream: StreamItem, release: ReleaseInfo, decodesHEVC: Bool = true) {
        self.stream = stream
        self.release = release
        resolutionLabel = release.resolution?.label ?? "—"
        rangeLabel = release.dynamicRange.map(Self.label)
        tone = switch release.dynamicRange {
        case .dolbyVision: .dolbyVision
        case .hdr10, .hdr10Plus, .hlg: .hdr
        case .sdr, nil: .standard
        }
        headline = Self.headline(release) ?? stream.providerName
        specs = [
            Self.audioText(release).map { Spec(symbol: "speaker.wave.2.fill", text: $0) },
            Self.languageText(release).map { Spec(symbol: "character.bubble.fill", text: $0) },
            Self.subtitleText(release).map { Spec(symbol: "captions.bubble.fill", text: $0) },
        ].compactMap { $0 }
        warnings = Self.warnings(release, decodesHEVC: decodesHEVC)
        sizeLabel = release.sizeBytes.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) }
        isPackSize = release.pack != nil && stream.behaviorHints?.videoSize == nil
        availability = stream.isInstant ? "Instantané" : release.peers.flatMap { $0 > 0 ? "\($0) pair\($0 > 1 ? "s" : "")" : nil }
        details = Self.details(stream: stream, release: release)
    }

    /// One sentence for VoiceOver, in reading order.
    var accessibilityLabel: String {
        ([resolutionLabel, rangeLabel, headline] + specs.map(\.text) + warnings + [sizeLabel, availability])
            .compactMap { $0 }
            .joined(separator: ", ")
    }

    // MARK: Wording

    private static func label(_ range: ReleaseInfo.DynamicRange) -> String {
        switch range {
        case .dolbyVision: "Dolby Vision"
        case .hdr10Plus: "HDR10+"
        case .hdr10: "HDR10"
        case .hlg: "HLG"
        case .sdr: "SDR"
        }
    }

    private static func headline(_ release: ReleaseInfo) -> String? {
        var parts: [String] = []
        switch release.pack {
        case .completeSeries: parts.append("Intégrale")
        case .season(let number): parts.append("Saison \(number) complète")
        case .collection: parts.append("Collection de films")
        case nil: break
        }
        switch release.origin {
        case .remux: parts.append("Remux Blu-ray")
        case .bluRay: parts.append("Blu-ray")
        case .web: parts.append("Web")
        case .tv: parts.append("Diffusion TV")
        case .dvd: parts.append("DVD")
        case .cam: parts.append("Filmé en salle")
        case nil: break
        }
        if let service = release.streamingService { parts.append(service) }
        parts += release.editions.map(label)
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private static func label(_ edition: ReleaseInfo.Edition) -> String {
        switch edition {
        case .imax: "IMAX"
        case .extended: "Version longue"
        case .directorsCut: "Director’s Cut"
        case .theatrical: "Version cinéma"
        case .uncut: "Non censurée"
        case .remastered: "Remasterisée"
        case .openMatte: "Open Matte"
        case .special: "Édition spéciale"
        case .criterion: "Criterion"
        }
    }

    /// "Atmos · TrueHD 7.1", "Dolby Digital+ 5.1", "AAC stéréo", "Son 5.1".
    static func audioText(_ release: ReleaseInfo) -> String? {
        let codec = release.audioCodec.map(label)
        let layout: String? = switch release.channels {
        case "2.0": "stéréo"
        case "1.0": "mono"
        default: release.channels
        }
        var mix = [codec, layout].compactMap { $0 }.joined(separator: " ")
        if codec == nil, let layout { mix = layout == "stéréo" || layout == "mono" ? layout.capitalized : "Son \(layout)" }
        let parts = [release.hasAtmos ? "Atmos" : nil, mix.isEmpty ? nil : mix].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private static func label(_ codec: ReleaseInfo.AudioCodec) -> String {
        switch codec {
        case .trueHD: "TrueHD"
        case .dtsX: "DTS:X"
        case .dtsHDMA: "DTS-HD MA"
        case .dtsHD: "DTS-HD"
        case .dts: "DTS"
        case .eac3: "Dolby Digital+"
        case .ac3: "Dolby Digital"
        case .aac: "AAC"
        case .flac: "FLAC"
        case .opus: "Opus"
        case .mp3: "MP3"
        case .pcm: "PCM"
        }
    }

    /// French first (the app's audience), then English, then the rest as listed; two names at most.
    static func languageText(_ release: ReleaseInfo) -> String? {
        let priority = ["fr": 0, "en": 1]
        let codes = release.audioLanguages.enumerated()
            .sorted { (priority[$0.element] ?? 2, $0.offset) < (priority[$1.element] ?? 2, $1.offset) }
            .map(\.element)
        guard !codes.isEmpty else { return release.isMultiAudio ? "Multilingue" : nil }
        let names = codes.map { languageName($0, frenchVariant: release.frenchVariant) }
        let shown = names.prefix(2).joined(separator: " · ")
        return names.count > 2 ? "\(shown) +\(names.count - 2)" : shown
    }

    private static func languageName(_ code: String, frenchVariant: String?) -> String {
        if code == "fr", frenchVariant == "VFQ" { return "Français (Québec)" }
        let name = Locale(identifier: "fr_FR").localizedString(forLanguageCode: code) ?? code.uppercased()
        return name.prefix(1).uppercased() + name.dropFirst()
    }

    private static func subtitleText(_ release: ReleaseInfo) -> String? {
        switch release.subtitles {
        case .french: "Sous-titres français"
        case .some: "Sous-titres"
        case .unknown: nil
        }
    }

    static func warnings(_ release: ReleaseInfo, decodesHEVC: Bool) -> [String] {
        [
            release.origin == .cam ? "Qualité caméra" : nil,
            release.isUpscaled ? "Image agrandie artificiellement" : nil,
            release.is3D ? "Image 3D côte à côte" : nil,
            release.videoCodec == .hevc && !decodesHEVC ? "HEVC non pris en charge par cet appareil" : nil,
            release.videoCodec == .av1 ? "AV1 : lecture exigeante" : nil,
            release.hasBurnedInSubtitles ? "Sous-titres incrustés" : nil,
        ].compactMap { $0 }
    }

    private static func details(stream: StreamItem, release: ReleaseInfo) -> [Detail] {
        let video = [
            release.videoCodec.map(label),
            release.is10Bit ? "10 bits" : nil,
        ].compactMap { $0 }.joined(separator: " ")
        return [
            release.fileName.flatMap { $0 == release.releaseName ? nil : Detail(label: "Fichier", value: $0) },
            video.isEmpty ? nil : Detail(label: "Vidéo", value: video),
            release.releaseGroup.map { Detail(label: "Groupe", value: $0) },
            // The extension, never the torrent site it scraped: the picker must not advertise file-sharing sites.
            Detail(label: "Extension", value: stream.providerName),
        ].compactMap { $0 }
    }

    private static func label(_ codec: ReleaseInfo.VideoCodec) -> String {
        switch codec {
        case .hevc: "HEVC"
        case .h264: "H.264"
        case .av1: "AV1"
        case .vc1: "VC-1"
        case .mpeg2: "MPEG-2"
        case .xvid: "XviD"
        }
    }
}

/// Quick filters over the picker, shown only when they split the list.
enum SourceFacet: Hashable, Sendable {
    case all
    case resolution(StreamQuality)
    case french

    var label: String {
        switch self {
        case .all: "Toutes"
        case .resolution(let quality): quality.label
        case .french: "En français"
        }
    }

    func includes(_ row: SourcePresentation) -> Bool {
        switch self {
        case .all: true
        case .resolution(let quality): row.release.resolution == quality
        case .french: row.release.audioLanguages.contains("fr")
        }
    }
}

extension SourcePresentation.Tone {
    /// Tile ink and tint; `nil` keeps the neutral surface.
    var tint: Color? {
        switch self {
        case .dolbyVision: Theme.Palette.dolbyVision
        case .hdr: Theme.Palette.hdr
        case .standard: nil
        }
    }
}
