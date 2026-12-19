import Foundation
import Testing
@testable import Plaid

/// What the app asked a moment ago is not asked again (scripts/perf): the title page's source lookup serves
/// « Lecture », and an answer TMDB just gave serves the next page that needs it.
struct RecentAnswersTests {
    @Test func aLookupJustDoneIsUsedOnceThenAskedAgain() async {
        let lookups = RecentLookups()
        let asked = Counter()
        let answer = StreamLookup(streams: [StreamItem(name: "A", url: "https://a")])
        let ask: @Sendable () async -> StreamLookup = {
            await asked.increment()
            return answer
        }
        let start = Date()
        _ = await lookups.lookup("movie|tt1|ext", now: start, ask)                      // the title page
        let second = await lookups.lookup("movie|tt1|ext", now: start + 5, ask)          // « Lecture »
        #expect(second == answer)
        #expect(await asked.value == 1)
        _ = await lookups.lookup("movie|tt1|ext", now: start + 6, ask)                  // « Réessayer »: asked again
        #expect(await asked.value == 2)
        _ = await lookups.lookup("movie|tt1|ext", now: start + 6 + RecentLookups.lifetime + 1, ask) // too old
        #expect(await asked.value == 3)
        _ = await lookups.lookup("movie|tt2|ext", now: start, ask)                      // another title
        #expect(await asked.value == 4)
    }

    @Test func aLookupWithoutSourcesIsNotKept() async {
        let lookups = RecentLookups()
        let asked = Counter()
        let ask: @Sendable () async -> StreamLookup = {
            await asked.increment()
            return StreamLookup(streams: [])
        }
        _ = await lookups.lookup("k", ask)
        _ = await lookups.lookup("k", ask)
        #expect(await asked.value == 2)
    }

    /// No network in this test: the session has nowhere to go, so an id can only come from the kept answer.
    @Test func anAnswerTMDBJustGaveIsNotAskedAgain() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [NoNetwork.self]
        let cache = URLCache(memoryCapacity: 1_000_000, diskCapacity: 0)
        configuration.urlCache = cache
        let service = TMDBService(session: URLSession(configuration: configuration))

        func keep(tmdbID: Int, sent: Date) throws {
            let url = try #require(URL(string: "https://api.themoviedb.org/3/movie/\(tmdbID)/external_ids?api_key=k"))
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = TimeZone(identifier: "GMT")
            formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
            let response = try #require(HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1",
                                                        headerFields: ["Date": formatter.string(from: sent)]))
            cache.storeCachedResponse(CachedURLResponse(response: response, data: Data(#"{"imdb_id":"tt\#(tmdbID)"}"#.utf8)),
                                      for: URLRequest(url: url))
        }
        try keep(tmdbID: 1, sent: Date().addingTimeInterval(-60))
        try keep(tmdbID: 2, sent: Date().addingTimeInterval(-TMDBService.answerFreshness - 60))

        #expect(await service.fetchExternalIMDbID(tmdbID: 1, type: .movie, apiKey: "k") == "tt1")
        #expect(await service.fetchExternalIMDbID(tmdbID: 2, type: .movie, apiKey: "k") == nil) // too old: asked, no network
    }

    @Test func theAwardsShowcaseIsTheSameWhenAskedAgain() {
        let first = AwardsService.shared.awardedShowcase(for: .movie, limit: 25)
        #expect(AwardsService.shared.awardedShowcase(for: .movie, limit: 25) == first)
    }
}

private actor Counter {
    private(set) var value = 0
    func increment() { value += 1 }
}

private final class NoNetwork: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() { client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet)) }
    override func stopLoading() {}
}
