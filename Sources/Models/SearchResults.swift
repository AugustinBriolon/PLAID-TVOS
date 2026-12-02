import Foundation

/// A person TMDB's search matched, with the trade they are known for.
public struct SearchPerson: Identifiable, Hashable, Sendable {
    public let member: CastMember
    /// TMDB's `known_for_department`: "Acting", "Directing", "Writing"…
    public let department: String?
    public var id: String { member.id }

    public init(member: CastMember, department: String?) {
        self.member = member
        self.department = department
    }

    /// « Réalisation », « Scénario », « Acteur·rice »… shown under the name.
    public var role: String? {
        switch department {
        case "Directing": "Réalisation"
        case "Writing": "Scénario"
        case "Acting": "Interprétation"
        case "Production": "Production"
        case .some(let other): other
        case nil: nil
        }
    }
}

/// What one search found (ADR 0046): films and series together in TMDB's order of relevance, the people and studios
/// it matched, and — when the query names someone or a studio — their works in front.
public struct SearchResults: Sendable, Equatable {
    /// The person or studio the query names, with what they made.
    public struct Spotlight: Sendable, Equatable {
        public let title: String
        public let person: CastMember?
        public let studio: BrandHub?
        public let works: [MediaItem]

        public init(title: String, person: CastMember? = nil, studio: BrandHub? = nil, works: [MediaItem]) {
            self.title = title
            self.person = person
            self.studio = studio
            self.works = works
        }
    }

    public var titles: [MediaItem]
    public var people: [SearchPerson]
    public var studios: [BrandHub]
    public var spotlight: Spotlight?

    public init(titles: [MediaItem] = [], people: [SearchPerson] = [], studios: [BrandHub] = [], spotlight: Spotlight? = nil) {
        self.titles = titles
        self.people = people
        self.studios = studios
        self.spotlight = spotlight
    }

    /// What the search looked for instead of the typed query, when that one was misspelt (« Spider-Man » for
    /// « spiederman »).
    public var correctedQuery: String?

    public var isEmpty: Bool { titles.isEmpty && people.isEmpty && studios.isEmpty && spotlight == nil }

    /// Case and accent folded, so « bong joon-ho » finds « Bong Joon-ho ».
    public static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "fr_FR"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// How well a title's name answers the query: 0 the same name, 1 it starts with it, 2 it holds it as a word,
    /// 3 anything else TMDB returned. The original title counts too (« Spirited Away » for « Le Voyage de Chihiro »).
    public static func relevanceTier(query: String, name: String, originalName: String?) -> Int {
        let wanted = fold(query)
        guard !wanted.isEmpty else { return 3 }
        let compactWanted = QueryCorrection.compact(query)
        return [name, originalName].compactMap { $0 }.map { candidate -> Int in
            let folded = fold(candidate)
            // Punctuation, spaces and a leading article aside: « spiderman » is « Spider-Man », « odyssee » « L'Odyssée ».
            let compact = QueryCorrection.compact(candidate)
            if folded == wanted || (!compactWanted.isEmpty && compact == compactWanted) { return 0 }
            if folded.hasPrefix(wanted) || (compactWanted.count >= 3 && compact.hasPrefix(compactWanted)) { return 1 }
            if " \(folded) ".contains(" \(wanted) ") || folded.contains(" \(wanted)") { return 2 }
            return 3
        }.min() ?? 3
    }

    /// A title's rank in the results: how well known it is, multiplied when its name is close to the query. A close
    /// name alone must not win: « Spirited Away » is first the Ghibli film, known in French under another title, not
    /// an obscure documentary of that exact name.
    public static func relevanceScore(tier: Int, popularity: Double) -> Double {
        max(popularity, 0.1) * [20, 8, 3, 1][min(max(tier, 0), 3)]
    }

    /// The person the query names: their name typed in full, or the first result of the search when the query is
    /// the start of their name (« tom han »).
    public static func namedPerson(_ query: String, people: [SearchPerson], firstResultIsPerson: Bool) -> SearchPerson? {
        let wanted = fold(query)
        guard wanted.count >= 3 else { return nil }
        if let exact = people.first(where: { fold($0.member.name) == wanted }) { return exact }
        guard firstResultIsPerson, let first = people.first, wanted.count >= 4, fold(first.member.name).hasPrefix(wanted) else { return nil }
        return first
    }

    /// The studio the query names: « pixar », « a24 », or the start of a longer name (« warner » for « Warner Bros. »).
    /// A title of that name wins: « Dune » is the film, not a studio called « Dùne ».
    public static func namedStudio(_ query: String, studios: [BrandHub], titles: [MediaItem]) -> BrandHub? {
        let wanted = fold(query)
        guard wanted.count >= 3 else { return nil }
        let namesATitle = titles.contains { title in
            let name = fold(title.name)
            return name == wanted || name.hasPrefix(wanted + " ") || name.hasPrefix(wanted + ":")
        }
        guard !namesATitle else { return nil }
        return studios.first { fold($0.name) == wanted } ?? studios.first { fold($0.name).hasPrefix(wanted + " ") }
    }
}
