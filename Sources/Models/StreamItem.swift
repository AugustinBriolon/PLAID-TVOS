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

/// Headers a stream's server needs (Stremio `proxyHeaders`): often a Referer or a User-Agent.
public struct StreamProxyHeaders: Codable, Hashable, Sendable {
    public let request: [String: String]?

    public init(request: [String: String]? = nil) { self.request = request }

    /// The headers libVLC can send, for the app's own requests to the same server.
    public var httpHeaders: [String: String] {
        Dictionary(uniqueKeysWithValues: playerOptions.compactMap { option in
            if option.hasPrefix(":http-referrer=") { return ("Referer", String(option.dropFirst(":http-referrer=".count))) }
            if option.hasPrefix(":http-user-agent=") { return ("User-Agent", String(option.dropFirst(":http-user-agent=".count))) }
            return nil
        })
    }

    /// libVLC per-media options for the headers it can send; others are dropped. Values are passed as one
    /// option each, so a quote or a newline in them cannot add another option.
    public var playerOptions: [String] {
        guard let request else { return [] }
        var options: [String] = []
        for (name, value) in request.sorted(by: { $0.key < $1.key }) {
            guard !value.contains(where: \.isNewline) else { continue }
            switch name.lowercased() {
            case "referer", "referrer": options.append(":http-referrer=\(value)")
            case "user-agent": options.append(":http-user-agent=\(value)")
            default: continue
            }
        }
        return options
    }
}

public struct StreamBehaviorHints: Codable, Hashable, Sendable {
    public let bingeGroup: String?
    public let filename: String?
    public let notWebReady: Bool?
    /// File size in bytes (Stremio protocol); more precise than the torrent size printed in the title.
    public let videoSize: Int64?
    public let proxyHeaders: StreamProxyHeaders?

    public init(
        bingeGroup: String? = nil,
        filename: String? = nil,
        notWebReady: Bool? = nil,
        videoSize: Int64? = nil,
        proxyHeaders: StreamProxyHeaders? = nil
    ) {
        self.bingeGroup = bingeGroup
        self.filename = filename
        self.notWebReady = notWebReady
        self.videoSize = videoSize
        self.proxyHeaders = proxyHeaders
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

    /// What the source contains (resolution, HDR, audio, languages, size…). Parses on every call: keep the result
    /// when you need it more than once (`StreamRanker`, `SourcePresentation` do).
    public var release: ReleaseInfo {
        ReleaseInfo(
            name: name, details: details, fileName: behaviorHints?.filename,
            bingeGroup: behaviorHints?.bingeGroup, videoSize: behaviorHints?.videoSize
        )
    }

    /// HEVC needs a hardware decoder the Apple TV HD does not have.
    public var isHEVC: Bool { release.videoCodec == .hevc }

    public var isInstant: Bool {
        matches(#"\[(RD|AD|PM|DL|TB|ED|OC|PKP)\+?\]|\bDebrid\b|⚡"#)
    }

    public var quality: StreamQuality { release.resolution ?? .sd }

    public var providerName: String {
        guard let name, !name.isEmpty else { return "Source" }
        let firstLine = name.components(separatedBy: .newlines).first ?? name
        let cleaned = firstLine
            .replacingOccurrences(of: #"\[[^\]]*\]"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"⚡"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)\binstant\b"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "Source" : cleaned
    }

    /// "4,4 Go", in the device's locale.
    public var sizeInfo: String? {
        release.sizeBytes.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) }
    }

    /// Raw first line from the extension (release string + emoji meta stay on later lines).
    public var parsedTitle: String {
        let lines = details.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        return lines.first ?? name ?? "Flux vidéo"
    }

    /// Title with scene/P2P tech tokens removed so the row reads as a name, not a dump.
    /// Falls back to `parsedTitle` when stripping would leave nothing meaningful.
    public var displayTitle: String {
        let raw = parsedTitle
        var text = Self.preferLatinTitle(raw)

        text = text.replacingOccurrences(of: #"\[[^\]]*\]"#, with: " ", options: .regularExpression)
        text = text.replacingOccurrences(
            of: #"\.(mkv|mp4|avi|m2ts|ts|mov)$"#,
            with: "",
            options: [.regularExpression, .caseInsensitive]
        )
        text = text.replacingOccurrences(of: #"-[A-Za-z0-9]+$"#, with: "", options: .regularExpression)

        // Strip tech tokens while separators are still `.` / `_` so `5.1` and `DTS-HD.MA` stay intact.
        let tech: [String] = [
            #"(?i)(?:^|[._ ])(2160p|1080p|720p|480p|4k|uhd|sd)(?=[._ ]|$)"#,
            #"(?i)(?:^|[._ ])(blu-?ray|bdremux|bdrip|brrip|web-?dl(?:rip)?|webrip|web|hdtv|remux|dvdrip|hdrip)(?=[._ ]|$)"#,
            #"(?i)(?:^|[._ ])(hevc|[xh]\.?265|[xh]\.?264|avc|av1|xvid)(?=[._ ]|$)"#,
            #"(?i)(?:^|[._ ])(dv|dovi|dolby[._ ]?vision|hdr10\+|hdr10|hdr)(?=[._ ]|$)"#,
            #"(?i)(?:^|[._ ])(atmos|truehd|dts[-._ ]?hd(?:[-._ ]?ma)?|dts|e-?ac-?3|dd\+|ddp|ac-?3|dd|aac|flac|opus)(?=[._ ]|$)"#,
            #"(?i)(?:^|[._ ])(7\.1|5\.1|2\.0)(?=[._ ]|$)"#,
            #"(?i)(?:^|[._ ])(multi|truefrench|vff|vfq|vostfr|vost|vf|vo)(?=[._ ]|$)"#,
            #"(?i)(?:^|[._ ])(yify|bokutox|rarbg|sparks|gears|ntb|flux|poke)(?=[._ ]|$)"#,
            #"(?i)(?:^|[._ ])(open[._ ]?matte|dual[._ ]?audio|dub)(?=[._ ]|$)"#,
        ]
        for pattern in tech {
            text = text.replacingOccurrences(of: pattern, with: ".", options: .regularExpression)
        }
        text = text
            .replacingOccurrences(of: #"[._]+"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        text = text.replacingOccurrences(of: #"\((\d{4})\)$"#, with: "$1", options: .regularExpression)

        return text.count >= 2 ? text : raw
    }

    /// "Local script / English Title" dumps → keep the Latin side.
    private static func preferLatinTitle(_ raw: String) -> String {
        guard raw.range(of: #"[\u0400-\u04FF]"#, options: .regularExpression) != nil else { return raw }
        let parts = raw.components(separatedBy: CharacterSet(charactersIn: "/|"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if let latin = parts.first(where: {
            $0.range(of: #"^[\x20-\x7E]+$"#, options: .regularExpression) != nil && $0.count >= 4
        }) {
            return latin
        }
        return raw
    }

    public var fullDescription: String {
        let trimmed = details.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        return (name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
