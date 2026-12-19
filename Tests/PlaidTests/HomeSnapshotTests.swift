import Foundation
import Testing
@testable import Plaid

/// The home of the last launch shows first, and the catalogs' answer replaces it (ADR 0100).
@MainActor
struct HomeSnapshotTests {
    private func store() -> HomeSnapshotStore {
        HomeSnapshotStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent("home-\(UUID().uuidString)"))
    }

    @Test func theNextLaunchShowsTheSavedPageWhenTheCatalogsFail() async {
        let snapshots = store()
        var service = StubService()
        service.catalogs["movie/top"] = (0..<12).map { movie("m\($0)") }
        service.catalogs["movie/Action"] = [movie("a1")]
        let first = HomeViewModel(scope: .movie, service: service, snapshots: snapshots)
        await first.load()
        #expect(first.state == .loaded)

        // The next launch, with no network at all: the saved page, not an error screen.
        var offline = StubService()
        offline.failingCatalogs = ["*"]
        let next = HomeViewModel(scope: .movie, service: offline, retryDelays: [.zero], snapshots: snapshots)
        await next.load()
        #expect(next.state == .loaded)
        #expect(next.top10.map(\.id) == first.top10.map(\.id))
        #expect(next.shelves == first.shelves)
        #expect(next.failureCount == 0)
    }

    @Test func theCatalogsAnswerReplacesTheSavedPage() async {
        let snapshots = store()
        var service = StubService()
        service.catalogs["movie/top"] = [movie("old1"), movie("old2")]
        await HomeViewModel(scope: .movie, service: service, snapshots: snapshots).load()

        service.catalogs["movie/top"] = [movie("new1"), movie("new2")]
        let next = HomeViewModel(scope: .movie, service: service, snapshots: snapshots)
        await next.load()
        #expect(next.top10.map(\.id) == ["new1", "new2"])
    }

    @Test func aPageOlderThanADayOrOfOtherRowsIsNotUsed() {
        let snapshots = store()
        let saved = Date()
        snapshots.write(scope: nil, language: "fr", rows: ["A", "B"], lists: [[movie("m1")], []], daily: [], now: saved)
        #expect(snapshots.read(scope: nil, language: "fr", rows: ["A", "B"], now: saved + 3600) != nil)
        #expect(snapshots.read(scope: nil, language: "fr", rows: ["A", "B"], now: saved + HomeSnapshotStore.lifetime + 1) == nil)
        #expect(snapshots.read(scope: nil, language: "fr", rows: ["A", "C"], now: saved + 3600) == nil) // rows changed
        #expect(snapshots.read(scope: nil, language: "en", rows: ["A", "B"], now: saved + 3600) == nil) // another language
        #expect(snapshots.read(scope: .movie, language: "fr", rows: ["A", "B"], now: saved + 3600) == nil) // another tab
    }

    /// Without a store, as every other test and the measures: nothing is read or written.
    @Test func withoutAStoreTheHomeLoadsFromTheCatalogsOnly() async {
        var offline = StubService()
        offline.failingCatalogs = ["*"]
        let model = HomeViewModel(scope: .movie, service: offline, retryDelays: [.zero])
        await model.load()
        #expect(model.state.isFailure)
    }
}
