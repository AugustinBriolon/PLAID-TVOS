import Foundation

/// Formatage lisible et localisé en français des pistes audio et sous-titres exposées par VLC/MKV.
/// Corrige les noms tronqués du type "Track 4" ou "European" en conservant/traduisant la langue réelle.
enum TrackDisplay {
    private static let languageMap: [String: String] = [
        "french": "Français", "fre": "Français", "fra": "Français", "fr": "Français",
        "english": "Anglais", "eng": "Anglais", "en": "Anglais",
        "spanish": "Espagnol", "spa": "Espagnol", "es": "Espagnol", "castilian": "Espagnol",
        "portuguese": "Portugais", "por": "Portugais", "pt": "Portugais",
        "german": "Allemand", "ger": "Allemand", "deu": "Allemand", "de": "Allemand",
        "italian": "Italien", "ita": "Italien", "it": "Italien",
        "japanese": "Japonais", "jpn": "Japonais", "ja": "Japonais",
        "korean": "Coréen", "kor": "Coréen", "ko": "Coréen",
        "dutch": "Néerlandais", "dut": "Néerlandais", "nld": "Néerlandais", "nl": "Néerlandais",
        "polish": "Polonais", "pol": "Polonais", "pl": "Polonais",
        "russian": "Russe", "rus": "Russe", "ru": "Russe",
        "arabic": "Arabe", "ara": "Arabe", "ar": "Arabe",
        "chinese": "Chinois", "chi": "Chinois", "zho": "Chinois", "zh": "Chinois",
        "turkish": "Turc", "tur": "Turc", "tr": "Turc",
        "swedish": "Suédois", "swe": "Suédois", "sv": "Suédois",
        "norwegian": "Norvégien", "nor": "Norvégien", "no": "Norvégien",
        "danish": "Danois", "dan": "Danois", "da": "Danois",
        "finnish": "Finnois", "fin": "Finnois", "fi": "Finnois",
        "greek": "Grec", "gre": "Grec", "ell": "Grec", "el": "Grec",
        "czech": "Tchèque", "cze": "Tchèque", "ces": "Tchèque", "cs": "Tchèque",
        "hungarian": "Hongrois", "hun": "Hongrois", "hu": "Hongrois",
        "romanian": "Roumain", "rum": "Roumain", "ron": "Roumain", "ro": "Roumain",
        "hindi": "Hindi", "hin": "Hindi", "hi": "Hindi",
        "thai": "Thaï", "tha": "Thaï", "th": "Thaï",
        "vietnamese": "Vietnamien", "vie": "Vietnamien", "vi": "Vietnamien",
        "hebrew": "Hébreu", "heb": "Hébreu", "he": "Hébreu",
        "ukrainian": "Ukrainien", "ukr": "Ukrainien", "uk": "Ukrainien",
        // Written in English by many releases; no flag of their own, so they show the globe. Codes that are also French or
        // English words (« est », « tel », « may », « cat ») are left out: track titles are scanned word by word.
        "indonesian": "Indonésien", "ind": "Indonésien", "malay": "Malais", "msa": "Malais",
        "filipino": "Filipino", "tagalog": "Tagalog", "persian": "Persan",
        "fas": "Persan", "bengali": "Bengali", "tamil": "Tamoul", "tam": "Tamoul",
        "telugu": "Télougou", "urdu": "Ourdou", "urd": "Ourdou", "catalan": "Catalan",
        "croatian": "Croate", "hrv": "Croate", "serbian": "Serbe", "srp": "Serbe",
        "slovak": "Slovaque", "slk": "Slovaque", "slovenian": "Slovène", "slv": "Slovène",
        "bulgarian": "Bulgare", "lithuanian": "Lituanien",
        "latvian": "Letton", "estonian": "Estonien",
        "icelandic": "Islandais", "isl": "Islandais",
    ]

    /// Language names as files write them in French, or in the language itself (« [Deutsch] »), so « Français (VFF) »
    /// is read as French.
    private static let frenchNames: [String: String] = [
        "français": "Français", "francais": "Français", "vff": "Français", "vf": "Français", "vfq": "Français",
        "anglais": "Anglais", "espagnol": "Espagnol", "allemand": "Allemand", "italien": "Italien", "japonais": "Japonais",
        "portugais": "Portugais", "néerlandais": "Néerlandais", "coréen": "Coréen", "chinois": "Chinois", "russe": "Russe",
        "deutsch": "Allemand", "italiano": "Italien", "español": "Espagnol", "espanol": "Espagnol",
        "castellano": "Espagnol", "português": "Portugais", "portugues": "Portugais", "nederlands": "Néerlandais",
        "svenska": "Suédois", "dansk": "Danois", "norsk": "Norvégien", "suomi": "Finnois", "polski": "Polonais",
        "čeština": "Tchèque", "magyar": "Hongrois", "русский": "Russe", "日本語": "Japonais", "한국어": "Coréen",
    ]

    /// Traduit un code ISO ou nom anglais de langue en libellé français propre.
    static func localizedLanguageName(_ raw: String) -> String? {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, cleaned.lowercased() != "und", cleaned.lowercased() != "undetermined" else { return nil }
        if let mapped = languageMap[cleaned.lowercased()] ?? frenchNames[cleaned.lowercased()] {
            return mapped
        }
        if let localized = Locale(identifier: "fr_FR").localizedString(forLanguageCode: cleaned) {
            return localized.prefix(1).uppercased() + localized.dropFirst()
        }
        return cleaned
    }

    /// A short title for a raw VLC track name: the language in French, then only what changes the choice.
    /// « Européenne descriptive [French] » → « Français · Audiodescription », « VO - English » → « Anglais (VO) ».
    static func title(_ name: String) -> String {
        let lower = name.lowercased()
        guard let language = language(in: name) else { return fallback(name) }
        var title = language
        if has(lower, #"\bvfq\b|qu[ée]b|canad"#) {
            title += " (Québec)"
        } else if language == "Espagnol", has(lower, #"latino|latam|am[ée]rica|m[ée]xic"#) {
            title += " (Amérique latine)"
        } else if language == "Espagnol", has(lower, #"castellano|castilian|españa|espana|spain"#) {
            title += " (Espagne)"
        } else if has(lower, #"\bvo\b|\bvost|original"#) {
            title += " (VO)"
        }
        let tags: [(pattern: String, label: String)] = [
            (#"descripti|audio\s*description|audiodescription|\bad\b"#, "Audiodescription"),
            (#"forc[eé]"#, "Forcés"),
            (#"\bsdh\b|\bcc\b|hearing|malentendant"#, "Malentendants"),
            (#"comment"#, "Commentaires"),
        ]
        let found = tags.filter { has(lower, $0.pattern) }.map(\.label)
        return ([title] + found).joined(separator: " · ")
    }

    /// Titles for a whole list: two tracks with the same title are told apart by their format, else by number. A single
    /// track left without a format of its own keeps the plain title (« Français » beside « Français · Image »).
    static func titles(for tracks: [MediaTrack]) -> [Int32: String] {
        let base = Dictionary(uniqueKeysWithValues: tracks.map { ($0.id, title($0.name)) })
        let counts = Dictionary(grouping: tracks, by: { base[$0.id] ?? "" })
        var result = base
        for (shared, group) in counts where group.count > 1 {
            let formats = group.map { format(in: $0.name) }
            let unique = formats.map { format in format.flatMap { formats.filter { $0 == format }.count == 1 ? $0 : nil } }
            let unlabeled = unique.filter { $0 == nil }.count
            for (index, track) in group.enumerated() {
                if let format = unique[index] {
                    result[track.id] = "\(shared) · \(format)"
                } else if unlabeled > 1 {
                    result[track.id] = "\(shared) · Piste \(index + 1)"
                }
            }
        }
        return result
    }

    /// Only languages with one obvious country. Arabic and Chinese are spoken in many (and a flag for Chinese is
    /// sensitive in Taiwan and Hong Kong): they get the globe, like languages missing here.
    private static let flags: [String: String] = [
        "Français": "🇫🇷", "Anglais": "🇬🇧", "Espagnol": "🇪🇸", "Allemand": "🇩🇪", "Italien": "🇮🇹", "Portugais": "🇵🇹",
        "Japonais": "🇯🇵", "Coréen": "🇰🇷", "Néerlandais": "🇳🇱", "Polonais": "🇵🇱", "Russe": "🇷🇺", "Turc": "🇹🇷",
        "Suédois": "🇸🇪", "Norvégien": "🇳🇴", "Danois": "🇩🇰", "Finnois": "🇫🇮", "Grec": "🇬🇷", "Tchèque": "🇨🇿",
        "Hongrois": "🇭🇺", "Roumain": "🇷🇴", "Hindi": "🇮🇳", "Thaï": "🇹🇭", "Vietnamien": "🇻🇳", "Hébreu": "🇮🇱",
        "Ukrainien": "🇺🇦",
    ]

    /// A flag that reads faster than the language name in a long list (owner's request). A language is not a country:
    /// the variant decides when the name gives one (Québec 🇨🇦, Amérique latine 🇲🇽); a language without one obvious
    /// country gets 🌐; a track with no known language gets nothing.
    static func flag(for track: MediaTrack) -> String? {
        guard let language = language(in: track.name) else { return nil }
        let title = title(track.name)
        if title.contains("(Québec)") { return "🇨🇦" }
        if title.contains("(Amérique latine)") { return "🇲🇽" }
        return flags[language] ?? "🌐"
    }

    /// Display order: French first, then each language together in the order the file first lists it; tracks with
    /// no known language last. Stable inside a language.
    static func ordered(_ tracks: [MediaTrack]) -> [MediaTrack] {
        let languages = tracks.map { language(in: $0.name) }
        var firstSeen: [String: Int] = [:]
        for (index, language) in languages.enumerated() where language != nil && firstSeen[language!] == nil {
            firstSeen[language!] = index
        }
        func rank(_ index: Int) -> (Int, Int, Int) {
            guard let language = languages[index] else { return (2, 0, index) }
            return (language == "Français" ? 0 : 1, firstSeen[language] ?? 0, index)
        }
        return tracks.indices.sorted { rank($0) < rank($1) }.map { tracks[$0] }
    }

    private static func language(in name: String) -> String? {
        if let range = name.range(of: #"\[([^\]]+)\]\s*$"#, options: .regularExpression) {
            let inside = String(name[range].dropFirst().prefix { $0 != "]" }).lowercased()
            if let known = languageMap[inside] ?? frenchNames[inside] { return known }
            // An ISO code the table lacks; « [Forced] » is not a language and falls through.
            if let localized = Locale(identifier: "fr_FR").localizedString(forLanguageCode: inside) {
                return localized.prefix(1).uppercased() + localized.dropFirst()
            }
        }
        // Whole words only, three letters or more: "de" or "it" inside a title are not languages.
        let words = name.lowercased().split { !$0.isLetter }.map(String.init)
        for word in words where word.count >= 3 {
            if let language = languageMap[word] ?? frenchNames[word] { return language }
        }
        return nil
    }

    private static func format(in name: String) -> String? {
        let formats: [(pattern: String, label: String)] = [
            (#"truehd"#, "TrueHD"), (#"dts[- ]?hd"#, "DTS-HD"), (#"\bdts\b"#, "DTS"), (#"e-?ac-?3|dd\+|digital plus"#, "E-AC3"),
            (#"\bac-?3\b|dolby digital"#, "AC3"), (#"\baac\b"#, "AAC"), (#"\bopus\b"#, "Opus"), (#"\bflac\b"#, "FLAC"),
            // Subtitles: what the viewer sees, not the codec. A picture (PGS, VobSub) cannot be restyled; text can.
            (#"\bpgs\b|\bsup\b|vobsub"#, "Image"), (#"\bsrt\b|subrip|\bass\b|\bssa\b|\btext\b"#, "Texte"),
        ]
        let lower = name.lowercased()
        return formats.first { has(lower, $0.pattern) }?.label
    }

    private static func has(_ text: String, _ pattern: String) -> Bool {
        text.range(of: pattern, options: .regularExpression) != nil
    }

    /// No language found: the name without bitrate, « Track 4 » as « Piste 4 ».
    private static func fallback(_ name: String) -> String {
        let cleaned = name
            .replacingOccurrences(of: #"\s*@\s*[0-9.,]+\s*[kKmM]?[bB](?:/s|ps)\b"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)^track\s+(\d+)$"#, with: "Piste $1", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "Piste" : cleaned
    }
}
