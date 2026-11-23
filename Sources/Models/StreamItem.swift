import Foundation

public struct StreamsResponse: Codable {
    public let streams: [StreamItem]?
}

public enum StreamQuality: Int, Comparable, Sendable {
    case sd = 0
    case hd720 = 1
    case fullHD = 2
    case uhd = 3

    public static func < (lhs: StreamQuality, rhs: StreamQuality) -> Bool { lhs.rawValue < rhs.rawValue }

    public var label: String {
        switch self {
        case .uhd: return "4K"
        case .fullHD: return "1080p"
        case .hd720: return "720p"
        case .sd: return "SD"
        }
    }
}

public struct StreamBehaviorHints: Codable, Hashable, Sendable {
    public let bingeGroup: String?
    public let filename: String?
    public let notWebReady: Bool?

    public init(
        bingeGroup: String? = nil,
        filename: String? = nil,
        notWebReady: Bool? = nil
    ) {
        self.bingeGroup = bingeGroup
        self.filename = filename
        self.notWebReady = notWebReady
    }
}

public struct StreamItem: Codable, Identifiable, Hashable, Sendable {
    public let name: String?
    public let title: String?
    public let description: String?
    public let url: String?
    public let infoHash: String?
    public let fileIdx: Int?
    public let externalUrl: String?
    public let behaviorHints: StreamBehaviorHints?
    /// The extension this stream came from, set by `MediaService` (absent from the extension's own JSON).
    /// Downloads are offered only for allowed extensions (ADR 0037).
    public var extensionURL: String?

    public init(
        name: String? = nil, title: String? = nil, description: String? = nil, url: String? = nil,
        infoHash: String? = nil, fileIdx: Int? = nil, externalUrl: String? = nil,
        behaviorHints: StreamBehaviorHints? = nil, extensionURL: String? = nil
    ) {
        self.name = name
        self.title = title
        self.description = description
        self.url = url
        self.infoHash = infoHash
        self.fileIdx = fileIdx
        self.externalUrl = externalUrl
        self.behaviorHints = behaviorHints
        self.extensionURL = extensionURL
    }

    /// Names this source without its link (links embed keys): the file name, else its labels. Used to find the same
    /// source again when a title is resumed (ADR 0041).
    public var sourceKey: String {
        behaviorHints?.filename ?? "\(name ?? "")|\(title ?? description ?? "")"
    }

    /// Stable across renders and extensions: the same source always yields the same id.
    public var id: String {
        if let url { return url }
        if let infoHash { return "\(infoHash):\(fileIdx ?? 0)" }
        if let externalUrl { return externalUrl }
        return "\(name ?? "")|\(title ?? "")|\(description ?? "")"
    }

    /// Extensions put details in `title` (legacy) or `description` (current protocol).
    private var details: String { title ?? description ?? "" }
    private var searchableText: String { "\(name ?? "") \(details) \(behaviorHints?.filename ?? "")" }

    private func matches(_ pattern: String) -> Bool {
        searchableText.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    // MARK: Playability

    /// Direct HTTP(S) links, plus local `file://` downloads for offline playback (no torrent engine).
    public var playableURL: URL? {
        guard let url, let parsed = URL(string: url) else { return nil }
        let scheme = parsed.scheme?.lowercased()
        guard scheme == "http" || scheme == "https" || scheme == "file" else { return nil }
        return parsed
    }

    public var isPlayable: Bool { playableURL != nil }

    /// True when an extension returned a diagnostic/filter notice rather than a playable stream or torrent.
    public var isNotice: Bool { !isPlayable && infoHash == nil }

    /// French reason shown when a source cannot be played on Apple TV.
    public var unplayableReason: String? {
        if isPlayable { return nil }
        if infoHash != nil { return "Type de source non pris en charge sur Apple TV" }
        if externalUrl != nil { return "Message de l’extension (configuration requise)" }
        return "Information de l’extension (aucun flux vidéo)"
    }

    /// HEVC needs a hardware decoder the Apple TV HD does not have.
    public var isHEVC: Bool { matches(#"\b(HEVC|[xh]\.?265)\b"#) }

    // MARK: Badges

    public var isInstant: Bool {
        matches(#"\[(RD|AD|PM|DL|TB|ED|OC|PKP)\+?\]|\bDebrid\b|⚡"#)
    }

    public var quality: StreamQuality {
        if matches(#"\b(4k|2160p|uhd)\b"#) { return .uhd }
        if matches(#"\b1080p\b"#) { return .fullHD }
        if matches(#"\b720p\b"#) { return .hd720 }
        return .sd
    }

    public var hdrBadge: String? {
        if matches(#"\b(DV|DoVi)\b|Dolby[ .]?Vision"#) { return "Dolby Vision" }
        if matches(#"\bHDR10\+"#) { return "HDR10+" }
        if matches(#"\bHDR(10)?\b"#) { return "HDR" }
        return nil
    }

    public var audioBadge: String? {
        if matches(#"\bAtmos\b"#) { return "Atmos" }
        if matches(#"\b(TrueHD|DTS-HD)\b"#) { return "TrueHD" }
        if matches(#"\b7\.1\b"#) { return "7.1" }
        if matches(#"\b5\.1\b"#) { return "5.1" }
        return nil
    }

    public var providerName: String {
        guard let name, !name.isEmpty else { return "Extension" }
        let firstLine = name.components(separatedBy: .newlines).first ?? name
        return firstLine
            .replacingOccurrences(of: #"\[[A-Z]{2,3}\+?\]"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var sizeInfo: String? { firstCapture(#"([0-9]+(?:[.,][0-9]+)?\s*(?:GB|MB|GiB|MiB))"#) }

    public var seedersInfo: String? { firstCapture(#"(?:👤|👥|seeds?:?)\s*([0-9]+)"#) }

    public var parsedTitle: String {
        let lines = details.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        return lines.first ?? name ?? "Flux vidéo"
    }

    public var fullDescription: String {
        let trimmed = details.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        return (name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func firstCapture(_ pattern: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return nil }
        let text = details
        guard let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[range])
    }
}
