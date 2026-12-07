import Foundation

/// Brings what a profile logged on Letterboxd into Plaid (ADR 0047): seen films become « Déjà vu », a heart or a
/// rating of 4 stars or more « J'aime », 2 stars or less « Je n'aime pas ». Letterboxd has no public API: the public
/// RSS feed of a member's diary carries TMDB ids for the last fifty or so films, and the account's export (a zip of
/// CSV files) carries the whole history by name and year: seen films, ratings, hearts and the watchlist.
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

    /// A page of the public watchlist, `page` from 1. Letterboxd has no watchlist feed: its page is read (ADR 0047).
    public static func watchlistURL(username: String, page: Int = 1) -> URL? {
        feedURL(username: username).flatMap { URL(string: page > 1 ? "../watchlist/page/\(page)/" : "../watchlist/", relativeTo: $0)?.absoluteURL }
    }

    /// The films of a watchlist page, newest addition first, by the « Name (Year) » each poster carries.
    /// shortcut: reads the page's HTML, upgrade if Letterboxd ever opens a watchlist feed or API.
    public static func parseWatchlistPage(_ html: String) -> [Film] {
        let pattern = try! NSRegularExpression(pattern: #"data-item-name="([^"]+)""#)
        return pattern.matches(in: html, range: NSRange(html.startIndex..., in: html)).compactMap { match in
            Range(match.range(at: 1), in: html).map { posterName(decodingEntities(String(html[$0]))) }
        }
    }

    /// « Heat (1995) » → Heat, 1995. A film without a year keeps its whole name.
    static func posterName(_ text: String) -> Film {
        guard text.hasSuffix(")"), let open = text.lastIndex(of: "("),
              case let year = String(text[text.index(after: open)..<text.index(before: text.endIndex)]),
              year.count == 4, Int(year) != nil else { return Film(name: text) }
        return Film(name: text[..<open].trimmingCharacters(in: .whitespaces), year: year)
    }

    private static func decodingEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        let named = ["&amp;": "&", "&quot;": "\"", "&#039;": "'", "&#39;": "'", "&apos;": "'", "&lt;": "<", "&gt;": ">"]
        return named.reduce(text) { $0.replacingOccurrences(of: $1.key, with: $1.value) }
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

    /// What a Letterboxd export says, file by file: the films seen with their rating and heart, and the watchlist.
    public struct Export: Equatable, Sendable {
        public var seen: [Film] = []
        public var watchlist: [Film] = []

        public init(seen: [Film] = [], watchlist: [Film] = []) {
            self.seen = seen
            self.watchlist = watchlist
        }

        public var isEmpty: Bool { seen.isEmpty && watchlist.isEmpty }
    }

    /// The files of an export, from its zip or picked one by one, by their path in the zip (or their file name).
    /// `likes/films.csv` holds the hearts; `deleted/` and `orphaned/` hold entries the member removed.
    public static func parseExport(_ files: [String: String]) -> Export {
        var seen: [Film] = [], export = Export()
        // ratings.csv last: it holds each film's current rating, the diary the rating of each viewing.
        let order = ["diary.csv", "watched.csv", "reviews.csv", "ratings.csv", "films.csv"]
        let paths = files.keys.filter { !$0.hasPrefix("deleted/") && !$0.hasPrefix("orphaned/") && !$0.hasPrefix("__MACOSX/") }
        for path in paths.sorted(by: { (order.firstIndex(of: fileName($0)) ?? 0) < (order.firstIndex(of: fileName($1)) ?? 0) }) {
            guard let text = files[path] else { continue }
            switch fileName(path) {
            case "watchlist.csv": export.watchlist += parseCSV(text)
            // `likes/films.csv`, or picked alone from the likes folder.
            case "films.csv": seen += parseCSV(text).map { var film = $0; film.liked = true; return film }
            case "diary.csv", "watched.csv", "reviews.csv", "ratings.csv": seen += parseCSV(text)
            default: continue
            }
        }
        export.seen = merged(seen)
        return export
    }

    private static func fileName(_ path: String) -> String { path.split(separator: "/").last.map(String.init)?.lowercased() ?? "" }

    /// One entry per film: a heart in any file stays, the last rating read wins. Fewer TMDB searches too: the diary,
    /// the watched list and the ratings name the same films.
    static func merged(_ films: [Film]) -> [Film] {
        var order: [String] = [], byKey: [String: Film] = [:]
        for film in films {
            let key = "\(film.name.lowercased())|\(film.year ?? "")"
            guard var known = byKey[key] else {
                order.append(key)
                byKey[key] = film
                continue
            }
            known.liked = known.liked || film.liked
            known.rating = film.rating ?? known.rating
            byKey[key] = known
        }
        return order.compactMap { byKey[$0] }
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

    /// TMDB titles found for Letterboxd entries, each with the entry it came from.
    public struct Matches: Sendable {
        public var items: [(film: Film, item: MediaItem)] = []
        public var notFound = 0
    }

    /// Searches running at once for films the export names without a TMDB id: one at a time, 472 films took minutes.
    static let searchConcurrency = 8
    /// Film details fetched at once after the search.
    static let detailBatch = 20

    /// Finds each film on TMDB: by its id when the feed gives one, else by name and year. `progress` gets the number
    /// of films looked up so far, out of `films.count`.
    public static func match(_ films: [Film], service: MediaProviding, language: String,
                             progress: (@MainActor (Int) -> Void)? = nil) async -> Matches {
        var matches = Matches()
        var byID: [Int: Film] = [:]
        var done = 0
        await withTaskGroup(of: (Film, Int?).self) { group in
            var pending = films.makeIterator()
            func enqueue() {
                guard let film = pending.next() else { return }
                group.addTask { (film, film.tmdbID == nil ? await findID(of: film, service: service) : film.tmdbID) }
            }
            for _ in 0..<searchConcurrency { enqueue() }
            for await (film, id) in group {
                if let id {
                    // The same film twice (a rewatch, or in two files): keep the strongest opinion.
                    if byID[id] == nil || (film.feedback != nil && byID[id]?.feedback == nil) { byID[id] = film }
                } else {
                    matches.notFound += 1
                }
                done += 1
                await progress?(done)
                enqueue()
            }
        }
        // In batches: a whole history at once drew TMDB's rate limit, and refused titles counted as not found.
        var items: [MediaItem] = []
        let ids = Array(byID.keys)
        for start in stride(from: 0, to: ids.count, by: detailBatch) {
            items += await service.fetchCuratedTitles(tmdbIDs: Array(ids[start..<min(start + detailBatch, ids.count)]),
                                                      type: .movie, language: language)
        }
        matches.items = items.compactMap { item in
            Int(item.id.dropFirst("tmdb:".count)).flatMap { byID[$0] }.map { (film: $0, item: item) }
        }
        matches.notFound += byID.count - matches.items.count
        return matches
    }

    /// Marks each film seen and records the opinion its rating gives. A film already seen keeps its state; an
    /// opinion already given in Plaid is never overwritten.
    @MainActor
    public static func apply(_ films: [Film], to library: LibraryStore, service: MediaProviding,
                             language: String? = nil, progress: (@MainActor (Int) -> Void)? = nil) async -> Summary {
        let matches = await match(films, service: service, language: language ?? AppPreferences.shared.metadataLanguage,
                                  progress: progress)
        var summary = Summary()
        summary.notFound = matches.notFound
        for (film, item) in matches.items {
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
        return summary
    }

    /// Adds the watchlist films to My List, except those already there or already seen: never removes one.
    /// Returns how many were added.
    @MainActor
    public static func addWatchlist(_ matches: Matches, to library: LibraryStore) -> Int {
        addToMyList(matches.items.map(\.item).filter { !library.isSeen(anyOf: [$0.id]) }, library: library)
    }

    /// Adds the chosen watchlist films to My List; one already there stays as it is. Returns how many were added.
    @MainActor
    @discardableResult
    public static func addToMyList(_ items: [MediaItem], library: LibraryStore) -> Int {
        let added = items.filter { !library.isInMyList($0.id) }
        added.forEach { library.toggleMyList($0) }
        return added.count
    }

    /// A film from the CSV export, found by name and year among TMDB's search results.
    private static func findID(of film: Film, service: MediaProviding) async -> Int? {
        guard let results = try? await service.searchCatalog(type: .movie, query: film.name), !results.isEmpty else { return nil }
        return bestMatch(year: film.year, among: results).flatMap { Int($0.id.dropFirst("tmdb:".count)) }
    }

    /// The same year first, else a year apart: Letterboxd dates a film by its first festival screening, TMDB often by
    /// its release, a year later.
    static func bestMatch(year: String?, among results: [MediaItem]) -> MediaItem? {
        guard let year, let wanted = Int(year) else { return results.first }
        return results.first { $0.releaseInfo == year }
            ?? results.first { $0.releaseInfo.flatMap(Int.init).map { abs($0 - wanted) == 1 } ?? false }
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
