import Foundation
@testable import Plaid

struct StubError: Error {}

/// Canned network responses keyed by request.
struct StubService: MediaProviding {
    var catalogs: [String: [MediaItem]] = [:]
    var failingCatalogs: Set<String> = []
    /// Every catalog fails its first calls, as on a network that drops for a moment.
    var outage: CatalogOutage?
    var searchResults: [MediaType: [MediaItem]] = [:]
    var details: [String: MediaDetail] = [:]
    var streams: [String: [StreamItem]] = [:]
    var streamDelay: Duration?
    var trailerKeys: [String: String] = [:]
    /// Keyed by `"movie/day"`, `"series/week"`…
    var trending: [String: [MediaItem]] = [:]
    /// Returned by `fetchCuratedTitles` when their id is asked for.
    var curated: [MediaItem] = []
    /// Misspelt query → what it meant, for `searchAll(query:correcting:)`.
    var corrections: [String: String] = [:]
    /// Returned as is by `searchAll` when set: people, studios and a spotlight, which the per-type stub cannot make.
    var fullResults: SearchResults?
    /// Pages of « Voir tout » (page number → titles); the number of pages is the dictionary's size.
    var searchPages: [Int: [MediaItem]] = [:]
    var peoplePages: [Int: [SearchPerson]] = [:]

    static func catalogKey(_ type: MediaType, _ genre: String?) -> String { "\(type.rawValue)/\(genre ?? "top")" }

    func fetchCatalog(type: MediaType, genre: String?) async throws -> [MediaItem] {
        let key = Self.catalogKey(type, genre)
        if failingCatalogs.contains(key) || failingCatalogs.contains("*") || outage?.fails(key) == true { throw StubError() }
        return catalogs[key] ?? []
    }

    func fetchCuratedTitles(tmdbIDs: [Int], type: MediaType, language: String) async -> [MediaItem] {
        tmdbIDs.compactMap { id in curated.first { $0.id == "tmdb:\(id)" && $0.type == type } }
    }

    func searchPage(type: MediaType, query: String, page: Int) async -> DiscoverPage {
        DiscoverPage(items: searchPages[page] ?? [], page: page, totalPages: searchPages.count)
    }

    func searchPeople(query: String, page: Int) async -> (people: [SearchPerson], totalPages: Int) {
        (peoplePages[page] ?? [], max(peoplePages.count, 1))
    }

    func searchAll(query: String, correcting: Bool) async throws -> SearchResults {
        if let fullResults { return fullResults }
        let titles = { (term: String) async throws in
            try await searchCatalog(type: .movie, query: term) + searchCatalog(type: .series, query: term)
        }
        if correcting, let corrected = corrections[query] {
            var results = SearchResults(titles: try await titles(corrected))
            results.correctedQuery = corrected
            return results
        }
        return SearchResults(titles: try await titles(query))
    }

    func searchCatalog(type: MediaType, query: String) async throws -> [MediaItem] {
        searchResults[type]?.filter { $0.name.localizedCaseInsensitiveContains(query) } ?? []
    }

    func fetchDetails(type: MediaType, id: String) async throws -> MediaDetail {
        guard let detail = details[id] else { throw StubError() }
        return detail
    }

    func fetchStreams(type: MediaType, id: String, extensionBaseURLs: [String]) async -> [StreamItem] {
        if let streamDelay { try? await Task.sleep(for: streamDelay) }
        return streams[id] ?? []
    }

    func fetchTrailerKey(type: MediaType, id: String) async -> String? { trailerKeys[id] }

    func fetchTrending(type: MediaType, period: String, language: String) async -> [MediaItem] {
        trending["\(type.rawValue)/\(period)"] ?? []
    }
}

final class InMemorySecretStorage: SecretStorage, @unchecked Sendable {
    var values: [String]?
    var failsOnSave = false

    init(_ values: [String]? = nil) { self.values = values }

    func load() -> [String]? { values }

    func save(_ values: [String]) -> Bool {
        guard !failsOnSave else { return false }
        self.values = values
        return true
    }
}

final class InMemoryCredentialStorage: CredentialStorage, @unchecked Sendable {
    var values: [String: String] = [:]

    func save(key: String, value: String) { values[key] = value }
    func load(key: String) -> String? { values[key] }
    func delete(key: String) { values[key] = nil }
}

func makeDefaults() -> UserDefaults {
    UserDefaults(suiteName: "tests.\(UUID().uuidString)")!
}

/// Clock advancing one second per call, so update order is deterministic.
final class TestClock: @unchecked Sendable {
    private var current = Date(timeIntervalSince1970: 1_000_000)
    func now() -> Date {
        current = current.addingTimeInterval(1)
        return current
    }
}

func movie(_ id: String, _ name: String = "Film", background: String? = "https://img/bg", description: String? = "Synopsis", genres: [String]? = ["Action"]) -> MediaItem {
    MediaItem(id: id, name: name, type: .movie, poster: "https://img/p", background: background, description: description, genres: genres)
}

func show(_ id: String, _ name: String = "Série") -> MediaItem {
    MediaItem(id: id, name: name, type: .series, poster: "https://img/p", background: "https://img/bg", description: "Synopsis", genres: ["Drama"])
}

func episode(_ season: Int, _ number: Int, show id: String = "tt1") -> VideoItem {
    VideoItem(id: "\(id):\(season):\(number)", name: "Ep \(number)", season: season, number: number)
}

func stream(_ name: String, _ title: String = "", url: String? = "https://cdn/x.mp4", infoHash: String? = nil) -> StreamItem {
    StreamItem(name: name, title: title, url: url, infoHash: infoHash)
}

/// Each catalog key fails its first `failures` calls, then answers.
final class CatalogOutage: @unchecked Sendable {
    private let failures: Int
    private var calls: [String: Int] = [:]
    private let lock = NSLock()

    init(failures: Int) { self.failures = failures }

    func fails(_ key: String) -> Bool {
        lock.withLock {
            calls[key, default: 0] += 1
            return calls[key, default: 0] <= failures
        }
    }
}
