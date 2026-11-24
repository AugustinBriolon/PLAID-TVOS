import Foundation

/// Brings what a profile logged on Letterboxd into Plaid (ADR 0047): seen films become « Déjà vu », a heart or a
/// rating of 4 stars or more « J'aime », 2 stars or less « Je n'aime pas ». Letterboxd has no public API: the public
/// RSS feed of a member's diary carries TMDB ids for the last fifty or so films, and the account's CSV export
/// carries the whole history by name and year.
public enum LetterboxdImport {
    public struct Film: Equatable, Sendable {
        public var tmdbID: Int?
        public var name: String
        public var year: String?
        /// 0.5 to 5 stars.
        public var rating: Double?
        public var liked: Bool

        public init(tmdbID: Int? = nil, name: String, year: String? = nil, rating: Double? = nil, liked: Bool = false) {
            self.tmdbID = tmdbID
            self.name = name
            self.year = year
            self.rating = rating
            self.liked = liked
        }

        /// The opinion a Letterboxd entry gives, or nil for a middling rating or none.
        public var feedback: TitleFeedback? {
            if liked || (rating ?? 0) >= 4 { return .liked }
            if let rating, rating <= 2 { return .disliked }
            return nil
        }
    }

    public struct Summary: Equatable, Sendable {
        public var seen = 0
        public var liked = 0
        public var disliked = 0
        public var notFound = 0
        /// Films the import found already marked seen in Plaid (an earlier import, or watched here).
        public var alreadySeen = 0

        public init() {}

        /// « 48 films marqués vus · 12 J'aime · 2 Je n'aime pas », plus what could not be matched.
        public var message: String {
            // A second import finds nothing new: « 0 film marqué vu » read as a failure.
            if seen == 0, liked == 0, disliked == 0, alreadySeen > 0 {
                let already = "\(alreadySeen) film\(alreadySeen > 1 ? "s" : "") de votre journal \(alreadySeen > 1 ? "sont" : "est") déjà marqué\(alreadySeen > 1 ? "s" : "") vu\(alreadySeen > 1 ? "s" : "")"
                return "Déjà à jour : \(already)." + (notFound > 0 ? " \(notFound) introuvable\(notFound > 1 ? "s" : "") sur TMDB." : "")
            }
            var parts = ["\(seen) film\(seen > 1 ? "s" : "") marqué\(seen > 1 ? "s" : "") vu\(seen > 1 ? "s" : "")"]
            if liked > 0 { parts.append("\(liked) J’aime") }
            if disliked > 0 { parts.append("\(disliked) Je n’aime pas") }
            if notFound > 0 { parts.append("\(notFound) introuvable\(notFound > 1 ? "s" : "") sur TMDB") }
            return parts.joined(separator: " · ")
        }
    }

    // MARK: Reading

    /// The public diary feed of `username`, or nil for a name that cannot be part of a URL.
    public static func feedURL(username: String) -> URL? {
        let name = username.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "@/"))
        guard !name.isEmpty, name.range(of: "^[A-Za-z0-9_]+$", options: .regularExpression) != nil else { return nil }
        return URL(string: "https://letterboxd.com/\(name)/rss/")
    }

    /// Diary entries of the RSS feed. Lists and reviews without a TMDB film id are skipped.
    public static func parseFeed(_ data: Data) -> [Film] {
        let reader = FeedReader()
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = false
        parser.delegate = reader
        parser.parse()
        return reader.films
    }

    /// A CSV of the Letterboxd export (watched, diary, ratings, films): any file with « Name » and « Year » columns;
    /// a « Rating » column adds the rating.
    public static func parseCSV(_ text: String) -> [Film] {
        let rows = csvRows(text)
        guard let header = rows.first else { return [] }
        let column = { (name: String) in header.firstIndex { $0.trimmingCharacters(in: .whitespaces) == name } }
        guard let nameIndex = column("Name") else { return [] }
        let yearIndex = column("Year"), ratingIndex = column("Rating")
        return rows.dropFirst().compactMap { row in
            guard row.indices.contains(nameIndex) else { return nil }
            let name = row[nameIndex].trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { return nil }
            let year = yearIndex.flatMap { row.indices.contains($0) ? row[$0] : nil }.flatMap { $0.isEmpty ? nil : $0 }
            let rating = ratingIndex.flatMap { row.indices.contains($0) ? Double(row[$0]) : nil }
            return Film(name: name, year: year, rating: rating)
        }
    }

    /// RFC 4180: quoted fields may hold commas, line breaks and doubled quotes.
    static func csvRows(_ text: String) -> [[String]] {
        var rows: [[String]] = [], row: [String] = [], field = ""
        var quoted = false
        var characters = text.makeIterator()
        var pending: Character?
        while let character = pending ?? characters.next() {
            pending = nil
            if quoted {
                if character == "\"" {
                    if let next = characters.next() {
                        if next == "\"" { field.append("\"") } else { quoted = false; pending = next }
                    } else { quoted = false }
                } else {
                    field.append(character)
                }
                continue
            }
            switch character {
            case "\"": quoted = true
            case ",": row.append(field); field = ""
            case "\n", "\r\n", "\r":
                row.append(field); field = ""
                if row != [""] { rows.append(row) }
                row = []
            default: field.append(character)
            }
        }
        row.append(field)
        if row != [""] { rows.append(row) }
        return rows
    }

    // MARK: Applying

    /// Finds each film on TMDB, marks it seen and records the opinion its rating gives. A film already seen keeps its
    /// state; an opinion already given in Plaid is never overwritten.
    @MainActor
    public static func apply(_ films: [Film], to library: LibraryStore, service: MediaProviding,
                             language: String? = nil) async -> Summary {
        let language = language ?? AppPreferences.shared.metadataLanguage
        var summary = Summary()
        var byID: [Int: Film] = [:]
        for film in films {
            var id = film.tmdbID
            if id == nil { id = await findID(of: film, service: service) }
            if let id {
                // The same film twice (a rewatch): keep the strongest opinion.
                if byID[id] == nil || (film.feedback != nil && byID[id]?.feedback == nil) { byID[id] = film }
            } else {
                summary.notFound += 1
            }
        }
        let items = await service.fetchCuratedTitles(tmdbIDs: Array(byID.keys), type: .movie, language: language)
        for item in items {
            guard let id = Int(item.id.dropFirst("tmdb:".count)), let film = byID[id] else { continue }
            if !library.isSeen(anyOf: [item.id]) {
                library.markSeen(item)
                summary.seen += 1
            } else {
                summary.alreadySeen += 1
            }
            let hasOpinion = library.feedbackEntries.contains { $0.id == item.id }
            if let feedback = film.feedback, !hasOpinion {
                library.setFeedback(feedback, for: item)
                if feedback == .liked { summary.liked += 1 } else { summary.disliked += 1 }
            }
        }
        summary.notFound += byID.count - items.count
        return summary
    }

    /// A film from the CSV export, found by name and year among TMDB's search results.
    private static func findID(of film: Film, service: MediaProviding) async -> Int? {
        guard let results = try? await service.searchCatalog(type: .movie, query: film.name), !results.isEmpty else { return nil }
        let match = results.first { $0.releaseInfo == film.year } ?? (film.year == nil ? results.first : nil)
        return match.flatMap { Int($0.id.dropFirst("tmdb:".count)) }
    }
}

/// Collects `letterboxd:` and `tmdb:` fields item by item.
private final class FeedReader: NSObject, XMLParserDelegate {
    var films: [LetterboxdImport.Film] = []
    private var fields: [String: String]?
    private var text = ""

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
                attributes: [String: String] = [:]) {
        if name == "item" { fields = [:] }
        text = ""
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        if name == "item" {
            if let fields, let id = fields["tmdb:movieId"].flatMap(Int.init), let title = fields["letterboxd:filmTitle"] {
                films.append(.init(tmdbID: id, name: title, year: fields["letterboxd:filmYear"],
                                   rating: fields["letterboxd:memberRating"].flatMap(Double.init),
                                   liked: fields["letterboxd:memberLike"] == "Yes"))
            }
            fields = nil
        } else if fields != nil {
            fields?[name] = text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }
}
