import Foundation

/// What a source actually contains, read from the labels an extension ships: its `name` (Torrentio puts a quality
/// hint on line 2), the `title`/`description` lines (release name, file name, `👤 💾 ⚙️` meta, language flags), the
/// file name and `bingeGroup` hints. Extensions disagree on format, so every field is optional and read from all of
/// them. Parse once per stream (`StreamItem.release`) and keep the result: the patterns are not free on an Apple TV HD.
public struct ReleaseInfo: Equatable, Sendable {
    public enum DynamicRange: Equatable, Sendable { case dolbyVision, hdr10Plus, hdr10, hlg, sdr }
    public enum Origin: Equatable, Sendable { case remux, bluRay, web, tv, dvd, cam }
    public enum VideoCodec: Equatable, Sendable { case hevc, h264, av1, vc1, mpeg2, xvid }
    public enum AudioCodec: Equatable, Sendable { case trueHD, dtsX, dtsHDMA, dtsHD, dts, eac3, ac3, aac, flac, opus, mp3, pcm }
    public enum Edition: Equatable, Sendable { case imax, extended, directorsCut, theatrical, uncut, remastered, openMatte, special, criterion }
    public enum Subtitles: Equatable, Sendable { case unknown, some, french }
    /// A torrent holding more than the requested video: its size is the whole pack's.
    public enum Pack: Equatable, Sendable { case completeSeries, season(Int), collection }

    public var resolution: StreamQuality?
    /// 4320p releases and "AI upscale" encodes: more pixels than the master ever had.
    public var isUpscaled = false
    public var is3D = false
    public var dynamicRange: DynamicRange?
    public var origin: Origin?
    /// Streaming service a WEB release was captured from ("Netflix").
    public var streamingService: String?
    public var editions: [Edition] = []
    public var videoCodec: VideoCodec?
    public var is10Bit = false
    public var audioCodec: AudioCodec?
    public var hasAtmos = false
    /// "7.1", "5.1", "2.0", "1.0".
    public var channels: String?
    /// ISO 639-1 codes of the audio tracks, in the order the extension lists them.
    public var audioLanguages: [String] = []
    public var isMultiAudio = false
    /// French dub flavour when the name says it: "VFF" (France), "VFQ" (Québec), "VF".
    public var frenchVariant: String?
    public var subtitles: Subtitles = .unknown
    public var hasBurnedInSubtitles = false
    public var sizeBytes: Int64?
    public var peers: Int?
    /// Where the extension found it ("1337x", "YggTorrent").
    public var tracker: String?
    public var releaseGroup: String?
    public var pack: Pack?
    /// The release name as the extension wrote it, for people who want the raw string.
    public var releaseName: String
    public var fileName: String?

    public init(name: String?, details: String?, fileName: String? = nil, bingeGroup: String? = nil, videoSize: Int64? = nil) {
        let lines = (details ?? "").components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        let nameLines = (name ?? "").components(separatedBy: .newlines)
        let textLines = lines.filter { !Self.isMetaLine($0) }
        releaseName = textLines.first ?? fileName ?? nameLines.first ?? ""
        let fileLine = textLines.dropFirst().first { Self.has(P.videoFile, $0) || $0.contains("/") }
        self.fileName = fileName ?? fileLine.map { String($0.split(separator: "/").last ?? Substring($0)) }

        // Everything that may name a format, file extensions removed (".ts" is not TeleSync).
        // Meta lines are left out: "💾 5.1 GB" is not a 5.1 mix.
        let labels = lines.filter { !Self.has(P.metaEmoji, $0) }.joined(separator: "\n")
        let technical = ([name, labels, fileName, bingeGroup?.replacingOccurrences(of: "|", with: " ")] as [String?])
            .compactMap { $0 }
            .joined(separator: "\n")
            .replacingOccurrences(of: #"(?i)\.(mkv|mp4|avi|m2ts|ts|mov|wmv|m4v|webm)\b"#, with: " ", options: .regularExpression)
        let qualityHint = nameLines.count > 1 ? nameLines[1] : nameLines.first ?? ""

        parseVideo(technical, qualityHint: qualityHint)
        parseAudio(technical)
        parseLanguages(technical, flagLines: lines)
        parseMeta(lines.joined(separator: "\n"), videoSize: videoSize)
        releaseGroup = Self.group(in: self.fileName ?? releaseName)
        if fileLine != nil { pack = Self.pack(in: releaseName) }
    }

    // MARK: Video

    private mutating func parseVideo(_ text: String, qualityHint: String) {
        if Self.has(P.uhd8k, text) {
            resolution = .uhd
            isUpscaled = true
        } else if let hinted = Self.resolution(in: qualityHint) {
            resolution = hinted
        } else {
            resolution = Self.resolution(in: text)
        }
        if Self.has(P.upscale, text) { isUpscaled = true }
        is3D = Self.has(P.threeD, text)

        if Self.has(P.dolbyVision, text) { dynamicRange = .dolbyVision }
        else if Self.has(P.hdr10Plus, text) { dynamicRange = .hdr10Plus }
        else if Self.has(P.hdr, text) { dynamicRange = .hdr10 }
        else if Self.has(P.hlg, text) { dynamicRange = .hlg }
        else if Self.has(P.sdr, text) || resolution != nil { dynamicRange = .sdr }

        if Self.has(P.cam, text) { origin = .cam }
        else if Self.has(P.remux, text) { origin = .remux }
        else if Self.has(P.bluRay, text) { origin = .bluRay }
        else if Self.has(P.web, text) { origin = .web }
        else if Self.has(P.tv, text) { origin = .tv }
        else if Self.has(P.dvd, text) { origin = .dvd }
        if origin == .web || origin == nil, let service = Self.services.first(where: { Self.has($0.pattern, text) }) {
            streamingService = service.name
            origin = .web
        }

        editions = Self.editions.filter { Self.has($0.pattern, text) }.map(\.edition)

        if Self.has(P.hevc, text) { videoCodec = .hevc }
        else if Self.has(P.av1, text) { videoCodec = .av1 }
        else if Self.has(P.h264, text) { videoCodec = .h264 }
        else if Self.has(P.vc1, text) { videoCodec = .vc1 }
        else if Self.has(P.xvid, text) { videoCodec = .xvid }
        else if Self.has(P.mpeg2, text) { videoCodec = .mpeg2 }
        is10Bit = Self.has(P.tenBit, text)
    }

    private static func resolution(in text: String) -> StreamQuality? {
        if has(P.uhd, text) { return .uhd }
        if has(P.fullHD, text) { return .fullHD }
        if has(P.hd720, text) { return .hd720 }
        if has(P.sd, text) { return .sd }
        return nil
    }

    // MARK: Audio

    private mutating func parseAudio(_ text: String) {
        hasAtmos = Self.has(P.atmos, text)
        audioCodec = Self.audioCodecs.first { Self.has($0.pattern, text) }?.codec
        if let match = Self.firstMatch(P.channels, text) {
            channels = match.dropFirst().filter { !$0.isEmpty }.joined(separator: ".")
        } else if let match = Self.firstMatch(P.channelCount, text) {
            channels = ["8": "7.1", "6": "5.1", "2": "2.0", "1": "1.0"][match[1]]
        } else if Self.has(P.mono, text) {
            channels = "1.0"
        }
    }

    // MARK: Languages

    private mutating func parseLanguages(_ text: String, flagLines: [String]) {
        var codes: [String] = []
        func add(_ code: String) { if !codes.contains(code) { codes.append(code) } }

        // Flags are the most reliable signal (Torrentio, Peerflix, Comet all print them).
        for line in flagLines where line.unicodeScalars.contains(where: Self.isRegionalIndicator) {
            for region in Self.regions(in: line) {
                if let code = Self.flagLanguages[region] { add(code) }
            }
        }
        // Then the words of the release name ("VFF", "Ita Eng", "[ES-EN]").
        for token in Self.tokens(in: text) {
            if let code = Self.wordLanguages[token] { add(code) }
        }
        if let match = Self.firstMatch(P.bracketCodes, text) {
            for code in match[1].lowercased().split(separator: "-") where Self.twoLetterCodes.contains(String(code)) {
                add(String(code))
            }
        }
        audioLanguages = codes

        if Self.has(P.vff, text) { frenchVariant = "VFF" }
        else if Self.has(P.vfq, text) { frenchVariant = "VFQ" }
        else if Self.has(P.vf, text) { frenchVariant = "VF" }
        isMultiAudio = Self.has(P.multiAudio, text) || (codes.count > 1 && Self.has(P.dub, text))

        if Self.has(P.frenchSubs, text) {
            subtitles = .french
            // VOSTFR names the subtitles, not a French audio track.
            if frenchVariant == nil, !Self.has(P.frenchAudioWord, text) { audioLanguages.removeAll { $0 == "fr" } }
        } else if Self.has(P.subs, text) {
            subtitles = .some
        }
        hasBurnedInSubtitles = Self.has(P.burnedIn, text)
    }

    // MARK: Size, health, tracker

    private mutating func parseMeta(_ text: String, videoSize: Int64?) {
        if let videoSize, videoSize > 0 {
            sizeBytes = videoSize
        } else if let match = Self.firstMatch(P.emojiSize, text) ?? Self.firstMatch(P.size, text) {
            sizeBytes = Self.bytes(match[1], unit: match[2])
        }
        if let match = Self.firstMatch(P.peers, text) { peers = Int(match[1]) }
        if let match = Self.firstMatch(P.tracker, text) {
            tracker = match[1].trimmingCharacters(in: .whitespaces)
        }
    }

    static func bytes(_ number: String, unit: String) -> Int64? {
        guard let value = Double(number.replacingOccurrences(of: ",", with: ".")) else { return nil }
        let scale: Double = switch unit.uppercased() {
        case "TB", "TIB", "TO": 1e12
        case "GB", "GIB", "GO": 1e9
        default: 1e6
        }
        return Int64(value * scale)
    }

    private static func group(in name: String) -> String? {
        let stem = name.replacingOccurrences(of: #"\.[A-Za-z0-9]{2,4}$"#, with: "", options: .regularExpression)
        guard let match = firstMatch(P.group, stem) else { return nil }
        let group = match[1]
        return notGroups.contains(group.lowercased()) || group.allSatisfy(\.isNumber) ? nil : group
    }

    private static func pack(in torrentName: String) -> Pack? {
        // Before "complete": "Complete Extended Trilogy" is a collection of films.
        if has(P.collection, torrentName) { return .collection }
        if has(P.completeSeries, torrentName) { return .completeSeries }
        if let match = firstMatch(P.season, torrentName), let number = match.dropFirst().compactMap({ Int($0) }).first {
            return .season(number)
        }
        return nil
    }

    /// `👤 12 💾 4 GB ⚙️ 1337x`, a flags-only line, Comet's `🔎 Indexer`: labels, not a release name.
    private static func isMetaLine(_ line: String) -> Bool {
        if has(P.metaEmoji, line) { return true }
        let letters = line.unicodeScalars.filter { CharacterSet.letters.contains($0) }
        return letters.isEmpty || line.unicodeScalars.contains(where: isRegionalIndicator) && letters.count < 16
    }
}

// MARK: - Vocabulary

private extension ReleaseInfo {
    /// Word boundaries that also split on `.` and `_`, which scene names use as spaces.
    static func word(_ alternatives: String) -> NSRegularExpression {
        regex(#"(?<![A-Za-z0-9])(?:"# + alternatives + #")(?![A-Za-z0-9])"#)
    }

    static func regex(_ pattern: String) -> NSRegularExpression {
        // swiftlint:disable:next force_try
        try! NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    }

    static func has(_ regex: NSRegularExpression, _ text: String) -> Bool {
        regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    /// Whole match then capture groups; empty strings for groups that did not take part.
    static func firstMatch(_ regex: NSRegularExpression, _ text: String) -> [String]? {
        guard let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (0..<match.numberOfRanges).map { index in
            Range(match.range(at: index), in: text).map { String(text[$0]) } ?? ""
        }
    }

    static func tokens(in text: String) -> [String] {
        text.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
    }

    static func isRegionalIndicator(_ scalar: Unicode.Scalar) -> Bool { (0x1F1E6...0x1F1FF).contains(scalar.value) }

    /// `🇬🇧 / 🇫🇷` → ["GB", "FR"].
    static func regions(in line: String) -> [String] {
        let letters = line.unicodeScalars.filter(isRegionalIndicator).map { Character(Unicode.Scalar($0.value - 0x1F1E6 + 65)!) }
        return stride(from: 0, to: letters.count - 1, by: 2).map { String(letters[$0...$0 + 1]) }
    }

    enum P {
        static let videoFile = regex(#"\.(mkv|mp4|avi|m2ts|ts|mov|wmv|m4v|webm)$"#)
        static let metaEmoji = regex(#"👤|👥|💾|⚙️|⚙|🌐|🔎|🔗|📦|🧲|🏷"#)

        static let uhd8k = word(#"4320p|8k"#)
        static let uhd = word(#"2160p|4k|uhd"#)
        static let fullHD = word(#"1080[pi]"#)
        static let hd720 = word(#"720p"#)
        static let sd = word(#"576p|540p|480p|360p|240p|sd|dvdrip|xvid|divx"#)
        static let upscale = regex(#"upscal|\bAI[ ._-]?(?:enhanced|remaster)"#)
        static let threeD = word(#"3d|3д|h?sbs|hou|half[ ._-]?(?:sbs|ou)|side[ ._-]?by[ ._-]?side|anaglyph"#)

        static let dolbyVision = word(#"dv|dovi|dolby[ ._-]?vision"#)
        static let hdr10Plus = regex(#"HDR10(?:\+|[ ._-]?plus)|HDR10P\b"#)
        static let hdr = word(#"hdr|hdr10|uhd[ ._-]?hdr"#)
        static let hlg = word(#"hlg"#)
        static let sdr = word(#"sdr"#)

        static let cam = word(#"cam|camrip|hdcam|hqcam|ts|hdts|telesync|pdvd|tc|hdtc|telecine|scr|screener|dvdscr|bdscr|hdtsrip"#)
        static let remux = regex(#"remux"#)
        static let bluRay = word(#"blu[ ._-]?ray|bluray|bdrip|brrip|bdmv|bd25|bd50|bd|uhd[ ._-]?bd"#)
        static let web = word(#"web[ ._-]?dl|webrip|web[ ._-]?rip|web|webhd|dlrip|ds4k"#)
        static let tv = word(#"hdtv|hdtvrip|tvrip|satrip|pdtv|dsr|dvb"#)
        static let dvd = word(#"dvdrip|dvd|dvd5|dvd9|dvdr"#)

        static let hevc = word(#"hevc|[xh][ .]?265"#)
        static let av1 = word(#"av1"#)
        static let h264 = word(#"avc|[xh][ .]?264"#)
        static let vc1 = word(#"vc[ ._-]?1"#)
        static let xvid = word(#"xvid|divx"#)
        static let mpeg2 = word(#"mpeg[ ._-]?2"#)
        static let tenBit = word(#"10[ ._-]?bits?|hi10p?"#)

        static let atmos = word(#"atmos"#)
        /// `7.1`, `5 1` (Torrentio swaps dots for spaces), glued to a codec (`DDP5.1`, `OPUS5.1`, `MA5.1`).
        /// Real layouts only: "1.0" or "8.1" are versions and episode numbers far more often than mixes.
        static let channels = regex(#"(?<![0-9])(?<![0-9]\.)(?:(7|6|5)[ .](1)|(2)[ .](0))(?![0-9])"#)
        static let mono = word(#"mono"#)
        static let channelCount = regex(#"(?<![A-Za-z0-9])([1268])[ ._-]?ch(?![A-Za-z])"#)

        static let bracketCodes = regex(#"\[([A-Z]{2}(?:-[A-Z]{2})+)\]"#)
        static let vff = word(#"vff|truefrench"#)
        static let vfq = word(#"vfq"#)
        static let vf = word(#"vf|vf2|vfi|french"#)
        static let multiAudio = word(#"multi|multi[ ._-]?audio|dual[ ._-]?audio|dual"#)
        static let dub = word(#"dub|dubbed|mvo|dvo|avo|dublado"#)
        static let frenchSubs = word(#"vostfr|subfrench|stfr|vost[ ._-]?fr|sub[s]?[ ._-]?(?:fr|fre|french)"#)
        static let frenchAudioWord = word(#"vff|vfq|vf|vf2|vfi|truefrench|french|multi"#)
        static let subs = word(#"subs?|multi[ ._-]?subs?|multisubs?|esubs?|subtitles?|subbed|napisy|swesub|nordic[ ._-]?subs|vost"#)
        static let burnedIn = word(#"hc|hardsub|hardsubs|hardcoded"#)

        static let emojiSize = regex(#"💾\s*([0-9]+(?:[.,][0-9]+)?)\s*(TB|TiB|GB|GiB|MB|MiB|To|Go|Mo)"#)
        static let size = regex(#"(?<![A-Za-z0-9])([0-9]+(?:[.,][0-9]+)?)\s?(TB|TiB|GB|GiB|MB|MiB)(?![A-Za-z])"#)
        static let peers = regex(#"(?:👤|👥|seeders?:?|seeds?:?)\s*([0-9]+)"#)
        static let tracker = regex(#"(?:⚙️|⚙|🔎|🔗)\s*([^\n👤💾🌐]+)"#)
        static let group = regex(#"-\s?([A-Za-z0-9]{2,15})\s*(?:\[[^\]]*\])?\s*$"#)

        static let completeSeries = regex(#"\b(?:complete|compl[eè]te|int[eé]grale|all[ ._-]?seasons|seasons?[ ._-]?\d+[ ._-]?[-–][ ._-]?\d+|S\d{1,2}[ ._-]?[-–][ ._-]?S?\d{1,2})\b"#)
        static let season = regex(#"(?:\bS(\d{1,2})(?![0-9]|[ ._-]?E\d)|\bseason[ ._-]?(\d{1,2})\b|\bsaison[ ._-]?(\d{1,2})\b|\btemporada[ ._-]?(\d{1,2})\b|Сезон:?\s?(\d{1,2}))"#)
        static let collection = regex(#"\b(?:trilog(?:y|ie)|duology|quadrilogy|collection|saga|\d+[ ._-]?films|\d+[ ._-]?movies|movies[ ._-]?pack)\b"#)
    }

    static let audioCodecs: [(pattern: NSRegularExpression, codec: AudioCodec)] = [
        (word(#"truehd"#), .trueHD),
        (word(#"dts[ ._:-]?x"#), .dtsX),
        (word(#"dts[ ._-]?hd[ ._-]?(?:ma|master(?:[ ._-]?audio)?)|dts[ ._-]?ma"#), .dtsHDMA),
        (word(#"dts[ ._-]?hd"#), .dtsHD),
        (word(#"dts"#), .dts),
        (regex(#"(?<![A-Za-z0-9])(?:e[ ._-]?ac[ ._-]?3|ddp|dd\+|dolby[ ._-]?digital[ ._-]?plus)(?![A-Za-z])"#), .eac3),
        (regex(#"(?<![A-Za-z0-9])(?:ac[ ._-]?3|dd|dolby[ ._-]?digital)(?![A-Za-z])"#), .ac3),
        (regex(#"(?<![A-Za-z0-9])aac(?![A-Za-z])"#), .aac),
        (word(#"flac"#), .flac),
        (regex(#"(?<![A-Za-z0-9])opus(?![A-Za-z])"#), .opus),
        (word(#"mp3"#), .mp3),
        (word(#"l?pcm"#), .pcm),
    ]

    static let editions: [(pattern: NSRegularExpression, edition: Edition)] = [
        (word(#"imax"#), .imax),
        (regex(#"\bextended\b|\bEE\b|version[ ._-]?longue|расширенная"#), .extended),
        (regex(#"director'?s[ ._-]?cut"#), .directorsCut),
        (word(#"theatrical"#), .theatrical),
        (word(#"uncut|unrated|uncensored"#), .uncut),
        (word(#"remaster(?:ed)?|remasteris[ée]e?"#), .remastered),
        (word(#"open[ ._-]?matte"#), .openMatte),
        (regex(#"special[ ._-]?edition|[ée]dition[ ._-]?sp[ée]ciale"#), .special),
        (word(#"criterion"#), .criterion),
    ]

    static let services: [(pattern: NSRegularExpression, name: String)] = [
        // Service tags only: "Mad Max" or "Disney's" in a title must not read as a WEB source.
        (word(#"nf"#), "Netflix"),
        (word(#"amzn"#), "Prime Video"),
        (word(#"dsnp|dsny"#), "Disney+"),
        (word(#"atvp"#), "Apple TV+"),
        (word(#"hmax|max(?=[ ._-]?web)"#), "Max"),
        (word(#"hulu(?=[ ._-]?web)"#), "Hulu"),
        (word(#"pcok"#), "Peacock"),
        (word(#"cr(?=[ ._-]?web)"#), "Crunchyroll"),
    ]

    static let flagLanguages: [String: String] = [
        "GB": "en", "US": "en", "FR": "fr", "ES": "es", "MX": "es", "AR": "es", "IT": "it", "RU": "ru", "UA": "uk",
        "IN": "hi", "PT": "pt", "BR": "pt", "PL": "pl", "DE": "de", "AT": "de", "JP": "ja", "KR": "ko", "CN": "zh",
        "TW": "zh", "HK": "zh", "SE": "sv", "NL": "nl", "NO": "nb", "DK": "da", "SA": "ar", "HU": "hu", "CZ": "cs",
        "TR": "tr", "FI": "fi", "IL": "he", "HR": "hr", "ID": "id", "GR": "el", "TH": "th", "MY": "ms", "RO": "ro",
        "VN": "vi", "BG": "bg", "RS": "sr",
    ]

    static let wordLanguages: [String: String] = [
        "french": "fr", "truefrench": "fr", "vff": "fr", "vfq": "fr", "vf": "fr", "vf2": "fr", "vfi": "fr", "fre": "fr",
        "fra": "fr", "français": "fr", "francais": "fr",
        "eng": "en", "english": "en", "ingles": "en", "inglés": "en", "anglais": "en",
        "spa": "es", "spanish": "es", "castellano": "es", "español": "es", "espanol": "es", "esp": "es", "latino": "es",
        "ita": "it", "italian": "it", "italiano": "it",
        "rus": "ru", "russian": "ru", "ukr": "uk", "ukrainian": "uk",
        "ger": "de", "german": "de", "deu": "de", "deutsch": "de",
        "por": "pt", "portuguese": "pt", "dublado": "pt",
        "pol": "pl", "polish": "pl", "lektor": "pl",
        "hindi": "hi", "hin": "hi", "tamil": "ta", "telugu": "te",
        "jap": "ja", "japanese": "ja", "jpn": "ja",
        "kor": "ko", "korean": "ko", "chi": "zh", "chinese": "zh", "mandarin": "zh", "cantonese": "zh",
        "dutch": "nl", "swedish": "sv", "turkish": "tr", "arabic": "ar", "hungarian": "hu", "hun": "hu", "czech": "cs",
    ]

    static let twoLetterCodes: Set<String> = ["fr", "en", "es", "it", "de", "pt", "ru", "ja", "ko", "zh", "pl", "nl"]

    /// Tail tokens that end a scene name without being a group (`WEB-DL`, `DTS-HD.MA`).
    static let notGroups: Set<String> = [
        "dl", "ma", "hd", "rip", "web", "x264", "x265", "h264", "h265", "hevc", "aac", "ac3", "dts", "dual", "multi",
        "1080p", "720p", "2160p", "4k", "eng", "ita", "fr", "sub", "subs", "complete",
    ]
}
