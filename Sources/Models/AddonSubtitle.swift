import Foundation

/// A subtitle file an extension offers for a title (Stremio `subtitles` resource).
public struct AddonSubtitle: Codable, Equatable, Sendable {
    public let id: String?
    public let url: String
    /// ISO 639-2 (`fre`, `eng`) or 639-1, as extensions send it.
    public let lang: String

    public init(id: String? = nil, url: String, lang: String) {
        self.id = id
        self.url = url
        self.lang = lang
    }

    /// Whether `lang` is the viewer's language, given as a two-letter code.
    public func isLanguage(_ code: String) -> Bool {
        let lower = lang.lowercased()
        return lower == code || Self.threeLetter[code]?.contains(lower) == true
    }

    private static let threeLetter: [String: Set<String>] = [
        "fr": ["fre", "fra", "fr-fr"], "en": ["eng", "en-us", "en-gb"], "es": ["spa", "es-es"], "de": ["ger", "deu"],
        "it": ["ita"], "pt": ["por", "pob", "pt-br"], "ja": ["jpn"],
    ]

    /// The `extra` path segment: what the extension needs to match a file, URL-encoded.
    public static func extra(filename: String?, videoSize: Int64?) -> String? {
        var parts: [String] = []
        if let videoSize, videoSize > 0 { parts.append("videoSize=\(videoSize)") }
        if let filename, let encoded = filename.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(.init(charactersIn: "-._~"))) {
            parts.append("filename=\(encoded)")
        }
        return parts.isEmpty ? nil : parts.joined(separator: "&")
    }
}

struct SubtitlesResponse: Decodable {
    let subtitles: [AddonSubtitle]?
}
