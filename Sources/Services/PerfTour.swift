#if DEBUG
import Foundation

/// Times the wait behind each feature, for `scripts/perf/measure.sh` (Debug builds only, `PLAID_DEBUG_PERF=1`).
/// Each line is `PLAIDPERF|feature|milliseconds`: « cold » is the first time since launch with an empty HTTP cache,
/// « again » the same thing asked a second time, as when a page is opened again.
@MainActor
enum PerfTour {
    static func runIfAsked() {
        guard ProcessInfo.processInfo.environment["PLAID_DEBUG_PERF"] != nil else { return }
        Task {
            // The app's own first page loads first: its requests must not share the tour's.
            try? await Task.sleep(for: .seconds(8))
            // Emptying the cache takes a moment: without the pause the « cold » pass still found the home's lists there.
            URLCache.shared.removeAllCachedResponses()
            try? await Task.sleep(for: .seconds(2))
            await run()
            print("PLAIDPERF|done|0")
        }
    }

    private static func run() async {
        let film = MediaItem(id: "tmdb:27205", name: "Inception", type: .movie)
        let series = MediaItem(id: "tmdb:1396", name: "Breaking Bad", type: .series)
        let service = MediaService()

        for pass in ["cold", "again"] {
            await time("home, one list \(pass)") { _ = try? await service.fetchCatalog(type: .movie, genre: nil) }
            await time("home, top 10 \(pass)") { _ = await service.fetchTrending(type: .movie, period: "day", language: "fr") }
            // A page is ready when its state says so: what it loads after that (trailers, more rows) is not waited for.
            for (name, scope) in [("home", MediaType?.none), ("films tab", .movie), ("series tab", .series)] {
                let model = HomeViewModel(scope: scope)
                await time("\(name) \(pass)", until: { model.state != .loading && model.state != .idle }) { await model.load() }
            }
            // The next launch: the page saved by the load just below shows first.
            await HomeViewModel(scope: nil, snapshots: perfSnapshots).load()
            let relaunched = HomeViewModel(scope: nil, snapshots: perfSnapshots)
            await time("home at the next launch \(pass)", until: { relaunched.state != .loading && relaunched.state != .idle }) {
                await relaunched.load()
            }
            for (name, item) in [("film page", film), ("series page", series)] {
                let model = DetailViewModel(item: item)
                await time("\(name) \(pass)", until: { model.state != .loading && model.state != .idle }) {
                    await model.loadIfNeeded(resumeSeason: nil)
                }
            }
            await time("search results \(pass)") { await search("matrix") }
            await time("person page \(pass)") { _ = await service.fetchPerson(personID: 6193, language: "fr") }
            if let saga = SagaTimeline.all.first {
                let model = SagaTimelineViewModel(timeline: saga)
                await time("saga page \(pass)", until: { model.state != .loading && model.state != .idle }) { await model.load() }
            }
            await time("release calendar \(pass)") { _ = await service.fetchReleases(of: [series, film]) }
            // `PLAID_DEBUG_PERF_EXTENSION`: a local extension that answers after a fixed delay (the script's).
            if let ext = ProcessInfo.processInfo.environment["PLAID_DEBUG_PERF_EXTENSION"] {
                await time("source lookup, film \(pass)") {
                    _ = await service.lookUpStreams(type: .movie, id: film.id, extensionBaseURLs: [ext])
                }
                // « Reprendre » on a series from the home row: its episode list, then its sources.
                await time("resume a series \(pass)") {
                    let detail = try? await service.fetchDetails(type: .series, id: series.id)
                    let episode = detail?.videos?.first?.id ?? series.id
                    _ = await service.lookUpStreams(type: .series, id: episode, extensionBaseURLs: [ext])
                }
            }
        }
    }

    private static let perfSnapshots = HomeSnapshotStore(
        directory: FileManager.default.temporaryDirectory.appendingPathComponent("PerfHomeSnapshots-\(UUID().uuidString)"))

    /// Typing a query to its results on screen, the debounce included.
    private static func search(_ query: String) async {
        let model = SearchViewModel()
        model.query = query
        for _ in 0..<4000 where model.state != .loaded && !model.state.isFailure {
            try? await Task.sleep(for: .milliseconds(5))
        }
    }

    /// Times `work` until `isReady`, then lets it finish, so that the next measure has the network to itself.
    private static func time(_ name: String, until isReady: @escaping () -> Bool, _ work: @escaping () async -> Void) async {
        let task = Task { await work() }
        await time(name) {
            for _ in 0..<15000 where !isReady() { try? await Task.sleep(for: .milliseconds(2)) }
        }
        await task.value
    }

    private static func time(_ name: String, _ work: () async -> Void) async {
        let start = ContinuousClock.now
        await work()
        let elapsed = ContinuousClock.now - start
        let ms = Double(elapsed.components.seconds) * 1000 + Double(elapsed.components.attoseconds) / 1e15
        print("PLAIDPERF|\(name)|\(String(format: "%.1f", ms))")
    }
}
#endif
