import Foundation
import Testing
@testable import Plaid

@MainActor
struct LibraryStoreTests {
    let defaults = makeDefaults()
    let clock = TestClock()

    private func makeStore() -> LibraryStore { LibraryStore(defaults: defaults, now: clock.now) }

    @Test func togglesMyListAndPersists() {
        let store = makeStore()
        store.toggleMyList(movie("tt1"))
        #expect(store.isInMyList("tt1"))
        #expect(makeStore().isInMyList("tt1"))
        store.toggleMyList(movie("tt1"))
        #expect(!store.isInMyList("tt1"))
    }

    @Test func anOpinionIsKeptPerProfileWithdrawnWhenRepeatedAndErasedWithTheProfile() {
        let store = makeStore()
        store.setFeedback(.liked, for: movie("tt1"))
        store.setFeedback(.disliked, for: movie("tt2"))
        #expect(makeStore().feedback(for: "tt1") == .liked)
        #expect(Set(store.feedbackEntries.map(\.id)) == ["tt1", "tt2"])

        // Changing one's mind replaces the opinion; saying the same thing twice withdraws it.
        store.setFeedback(.disliked, for: movie("tt1"))
        #expect(store.feedback(for: "tt1") == .disliked)
        store.setFeedback(.disliked, for: movie("tt1"))
        #expect(store.feedback(for: "tt1") == nil)

        let other = UUID()
        let before = store.tasteSignature
        store.switchProfile(to: other)
        #expect(store.feedbackEntries.isEmpty)
        #expect(store.tasteSignature != before)

        LibraryStore.erase(profileID: LibraryStore.defaultProfileID, from: defaults)
        #expect(makeStore().feedbackEntries.isEmpty)
    }

    @Test func progressMovesToTheAddOnNumbering() {
        let store = makeStore()
        let show = MediaItem(id: "tmdb:117465", name: "Hell's Paradise", type: .series)
        store.updateProgress(item: show, video: VideoItem(id: "tt13911284:1:14", season: 1, number: 14), position: 300, duration: 1400)
        let renamed = VideoItem(id: "tt13911284:2:1", season: 2, number: 1, formerID: "tt13911284:1:14")
        #expect(store.adoptRenamedEpisodes([renamed]) == 1)
        let entry = store.continueWatching().first
        #expect(entry?.video?.id == "tt13911284:2:1")
        #expect(entry?.video?.season == 2)
        #expect(entry?.position == 300)
        #expect(store.resumePosition(for: "tt13911284:1:14") == nil)
        #expect(store.adoptRenamedEpisodes([renamed]) == 0) // already moved
    }

    /// The old id came back newer than the new one (another screen, before its update): the newer wins, once.
    @Test func renamedProgressKeepsTheMoreRecentOfBoth() {
        let store = makeStore()
        let show = MediaItem(id: "tmdb:117465", name: "Hell's Paradise", type: .series)
        store.updateProgress(item: show, video: VideoItem(id: "tt13911284:2:1", season: 2, number: 1), position: 100, duration: 1400)
        store.updateProgress(item: show, video: VideoItem(id: "tt13911284:1:14", season: 1, number: 14), position: 700, duration: 1400)
        let renamed = VideoItem(id: "tt13911284:2:1", season: 2, number: 1, formerID: "tt13911284:1:14")
        #expect(store.adoptRenamedEpisodes([renamed]) == 1)
        #expect(store.allProgress.count == 1)
        #expect(store.resumePosition(for: "tt13911284:2:1") == 700)
    }

    @Test func seenTitlesSeedSuggestionsAndCanBeUndone() {
        let store = makeStore()
        let film = MediaItem(id: "tmdb:603", name: "Matrix", type: .movie)
        store.markSeen(film)
        #expect(store.isSeen(anyOf: ["tt0133093", "tmdb:603"]))
        #expect(store.continueWatching().isEmpty) // seen, not something to resume
        #expect(Recommender.seeds(progress: store.allProgress, feedback: [], scope: nil).map(\.item.id) == ["tmdb:603"])
        #expect(makeStore().isSeen(anyOf: ["tmdb:603"])) // persisted
        store.unmarkSeen(anyOf: ["tt0133093", "tmdb:603"])
        #expect(!store.isSeen(anyOf: ["tmdb:603"]))
        #expect(store.allProgress.isEmpty)
    }

    @Test func calendarReleasesKnowWhetherTheyWereWatched() {
        let store = makeStore()
        let series = MediaItem(id: "tmdb:1416", name: "Grey's Anatomy", type: .series)
        let day = Date(timeIntervalSince1970: 0)
        let seventh = CalendarEntry(title: series, kind: .episode(season: 23, number: 7, name: nil), date: day)
        let eighth = CalendarEntry(title: series, kind: .episode(season: 23, number: 8, name: nil), date: day)
        // Played through an add-on: its id is IMDb's, only the season and number match the calendar.
        store.updateProgress(item: series, video: VideoItem(id: "tt0413573:23:7", season: 23, episode: 7), position: 95, duration: 100)
        store.updateProgress(item: series, video: VideoItem(id: "tt0413573:23:8", season: 23, episode: 8), position: 10, duration: 100)
        #expect(store.watchedReleaseIDs().contains(seventh.id))
        #expect(!store.watchedReleaseIDs().contains(eighth.id)) // started, not finished
        let film = MediaItem(id: "tmdb:603", name: "Matrix", type: .movie)
        let release = CalendarEntry(title: film, kind: .movie, date: day)
        #expect(!store.watchedReleaseIDs().contains(release.id))
        store.markSeen(film)
        #expect(store.watchedReleaseIDs().contains(release.id))
    }

    @Test func playbackChoicesPersistPerProfileAndAreErasedWithIt() {
        let store = makeStore()
        store.rememberPlayback(for: "tt1") { $0.sourceKey = "Film.mkv"; $0.subtitleTitle = "Français" }
        #expect(makeStore().playbackChoice(for: "tt1")?.subtitleTitle == "Français")
        store.switchProfile(to: UUID())
        #expect(store.playbackChoice(for: "tt1") == nil)
        LibraryStore.erase(profileID: LibraryStore.defaultProfileID, from: defaults)
        #expect(makeStore().playbackChoice(for: "tt1") == nil)
    }

    @Test func aWithdrawnOpinionIsRememberedForSync() {
        let store = makeStore()
        store.setFeedback(.liked, for: movie("tt1"))
        let revision = store.syncRevision
        store.setFeedback(.liked, for: movie("tt1"))
        #expect(store.withdrawnFeedbackEntries["tt1"] != nil)
        #expect(store.syncRevision != revision, "an opinion change must reach the account")
        store.setFeedback(.disliked, for: movie("tt1"))
        #expect(store.withdrawnFeedbackEntries["tt1"] == nil)
        #expect(makeStore().feedback(for: "tt1") == .disliked)
    }

    @Test func remoteOpinionsApplyOnlyWhenNewer() {
        let store = makeStore()
        store.setFeedback(.liked, for: movie("tt1"))
        let mine = store.feedbackEntries[0].updatedAt
        // Older on the account: ignored. Newer: wins, a withdrawal included. A title-less opinion is skipped.
        store.mergeRemoteFeedback([RemoteFeedback(titleID: "tt1", item: nil, value: .disliked, updatedAt: mine.addingTimeInterval(-10))])
        #expect(store.feedback(for: "tt1") == .liked)
        store.mergeRemoteFeedback([
            RemoteFeedback(titleID: "tt1", item: nil, value: nil, updatedAt: mine.addingTimeInterval(10)),
            RemoteFeedback(titleID: "tt2", item: movie("tt2"), value: .disliked, updatedAt: mine),
            RemoteFeedback(titleID: "tt3", item: nil, value: .liked, updatedAt: mine),
        ])
        #expect(store.feedback(for: "tt1") == nil)
        #expect(store.withdrawnFeedbackEntries["tt1"] == mine.addingTimeInterval(10))
        #expect(store.feedback(for: "tt2") == .disliked)
        #expect(store.feedback(for: "tt3") == nil)
        #expect(makeStore().feedback(for: "tt2") == .disliked)
    }

    @Test func togglesMyListAcrossTMDBAndIMDbAliases() {
        let store = makeStore()
        let preResolved = movie("tmdb:12345")
        let canonical = movie("tt9999999")
        let aliases = ["tmdb:12345", "tt9999999"]

        // Added before resolution under TMDB ID
        store.toggleMyList(preResolved, aliases: aliases)
        #expect(store.isInMyList(anyOf: aliases))

        // Toggling with canonical IMDb item removes the TMDB entry instead of duplicating
        store.toggleMyList(canonical, aliases: aliases)
        #expect(!store.isInMyList(anyOf: aliases))
        #expect(store.myList.isEmpty)

        // Added after resolution under IMDb ID: a page opened from the TMDB catalog item still finds it,
        // because it looks the title up with every id it knows (`DetailViewModel.idAliases`).
        store.toggleMyList(canonical, aliases: aliases)
        #expect(store.isInMyList(anyOf: aliases))
        #expect(store.isInMyList("tt9999999"))
        #expect(!store.isInMyList("tmdb:12345"))
        #expect(store.myList.count == 1)
    }

    @Test func resumesOnlyBetweenThresholds() {
        let store = makeStore()
        store.updateProgress(item: movie("a"), video: nil, position: 10, duration: 6000)
        store.updateProgress(item: movie("b"), video: nil, position: 1200, duration: 6000)
        store.updateProgress(item: movie("c"), video: nil, position: 5900, duration: 6000)
        #expect(store.resumePosition(for: "a") == nil)
        #expect(store.resumePosition(for: "b") == 1200)
        #expect(store.resumePosition(for: "c") == nil)
        #expect(store.isWatched("c"))
        #expect(store.continueWatching().map(\.item.id) == ["b", "a"])
    }

    @Test func continueWatchingShowsLatestEpisodePerShow() {
        let store = makeStore()
        let series = show("tt1")
        store.updateProgress(item: series, video: episode(1, 1), position: 2000, duration: 2400)
        store.queueNextEpisode(item: series, next: episode(1, 2))
        let entries = store.continueWatching(type: .series)
        #expect(entries.count == 1)
        #expect(entries.first?.video?.id == "tt1:1:2")
        #expect(store.continueWatching(type: .movie).isEmpty)
    }

    @Test func ignoresInvalidDurations() {
        let store = makeStore()
        store.updateProgress(item: movie("a"), video: nil, position: 10, duration: .nan)
        store.updateProgress(item: movie("a"), video: nil, position: 10, duration: 0)
        #expect(store.progress(for: "a") == nil)
    }

    @Test func capsHistory() {
        let store = makeStore()
        for index in 0..<(LibraryStore.maxProgressEntries + 5) {
            store.updateProgress(item: movie("m\(index)"), video: nil, position: 100, duration: 1000)
        }
        #expect(store.progress(for: "m0") == nil)
        #expect(store.progress(for: "m204") != nil)
        #expect(makeStore().continueWatching().count == LibraryStore.maxProgressEntries)
    }

    /// A binge or a big import fills the history with finished titles: the film left halfway stays resumable.
    @Test func finishedTitlesNeverPushOutTheOnesInProgress() {
        let store = makeStore()
        store.updateProgress(item: movie("halfway"), video: nil, position: 1200, duration: 6000)
        for index in 0..<(LibraryStore.maxProgressEntries + 5) { store.markSeen(movie("m\(index)")) }
        #expect(store.resumePosition(for: "halfway") == 1200)
        #expect(store.allProgress.count == LibraryStore.maxProgressEntries)
        #expect(store.isWatched("m204"))
    }

    @Test func resumeButtonTitles() {
        let entry = PlaybackProgress(item: show("tt1"), video: episode(2, 3), position: 600, duration: 2400, updatedAt: .now)
        #expect(entry.resumeButtonTitle == "Reprendre S2:É3")
        #expect(entry.remainingLabel == "30 min restantes")
        let queued = PlaybackProgress(item: show("tt1"), video: episode(2, 4), position: 0, duration: 0, updatedAt: .now)
        #expect(queued.resumeButtonTitle == "Lecture S2:É4")
        #expect(queued.remainingLabel == nil)
    }

    @Test func thePlayButtonNamesTheEpisodeItPlays() {
        let store = makeStore()
        let episodes = [episode(1, 1), episode(1, 2), episode(0, 1)]
        #expect(store.playButtonTitle(resume: nil, nextUp: store.nextUp(in: episodes)) == "Lecture")
        store.updateProgress(item: show("tt1"), video: episodes[0], position: 2400, duration: 2400)
        #expect(store.playButtonTitle(resume: nil, nextUp: store.nextUp(in: episodes)) == "Lecture S1:É2")
        store.updateProgress(item: show("tt1"), video: episodes[1], position: 600, duration: 2400)
        #expect(store.playButtonTitle(resume: nil, nextUp: store.nextUp(in: episodes)) == "Reprendre S1:É2")
        // Everything seen: from the first episode again, never into the specials.
        store.updateProgress(item: show("tt1"), video: episodes[1], position: 2400, duration: 2400)
        #expect(store.nextUp(in: episodes) == nil)
    }

    @Test func anEpisodeNotOutYetIsNeverNext() {
        let store = makeStore()
        store.updateProgress(item: show("tt1"), video: episode(1, 1), position: 2400, duration: 2400)
        let announced = VideoItem(id: "tt1:1:2", season: 1, number: 2, released: "2999-01-01")
        #expect(store.nextUp(in: [episode(1, 1), announced]) == nil)
    }
}

@MainActor
struct ContinueWatchingRemovalTests {
    @Test func removingATitleKeepsWatchedEpisodes() {
        let store = LibraryStore(defaults: makeDefaults(), now: TestClock().now)
        let series = show("tt1")
        store.updateProgress(item: series, video: episode(1, 1), position: 2390, duration: 2400)
        store.queueNextEpisode(item: series, next: episode(1, 2))
        store.updateProgress(item: movie("m1"), video: nil, position: 600, duration: 6000)

        store.removeFromContinueWatching(titleID: "tt1")

        #expect(store.continueWatching().map(\.item.id) == ["m1"])
        #expect(store.isWatched("tt1:1:1"))
        #expect(store.progress(for: "tt1:1:2") == nil)
        #expect(store.resumeEntry(forTitle: "tt1") == nil)
    }

    @Test func deletedMyListSurvivesRemoteMergeUntilReAdded() {
        let defaults = makeDefaults()
        let clock = TestClock()
        let store = LibraryStore(defaults: defaults, now: clock.now)
        let item = movie("tt1")

        store.toggleMyList(item)
        let tAdd = store.myListAddedAt(for: "tt1")!
        store.toggleMyList(item)
        let tDel = store.deletedMyListEntries["tt1"]!
        #expect(!store.isInMyList("tt1"))
        #expect(tDel > tAdd)

        // Remote pull still holding the older copy must NOT resurrect it.
        store.mergeRemote(items: [item], remoteTimestamps: ["tt1": tAdd], remoteDeletions: [:])
        #expect(!store.isInMyList("tt1"))

        // Re-adding later clears the tombstone and survives remote old deletion tombstones.
        store.toggleMyList(item)
        store.mergeRemote(items: [], remoteTimestamps: [:], remoteDeletions: ["tt1": tDel])
        #expect(store.isInMyList("tt1"))
    }

    @Test func deletedProgressSurvivesRemoteMergeAndAppliesRemoteTombstone() {
        let defaults = makeDefaults()
        let clock = TestClock()
        let store = LibraryStore(defaults: defaults, now: clock.now)
        let item = movie("m1")

        store.updateProgress(item: item, video: nil, position: 500, duration: 5000)
        let tWatch = store.progress(for: "m1")!.updatedAt
        let revisionBeforeDelete = store.syncRevision
        store.removeFromContinueWatching(titleID: "m1")
        let tDelete = store.deletedProgressEntries["m1"]!
        #expect(store.syncRevision > revisionBeforeDelete)
        #expect(store.continueWatching().isEmpty)

        // Older remote progress must NOT resurrect the deleted entry.
        let staleRemote = PlaybackProgress(item: item, video: nil, position: 500, duration: 5000, updatedAt: tWatch)
        store.mergeRemote(progress: [staleRemote], remoteDeletions: [:])
        #expect(store.continueWatching().isEmpty)

        // Re-watching later survives an older remote tombstone, while a newer remote tombstone removes it.
        store.updateProgress(item: item, video: nil, position: 800, duration: 5000)
        let tRewatch = store.progress(for: "m1")!.updatedAt
        store.mergeRemote(progress: [], remoteDeletions: ["m1": tDelete])
        #expect(store.continueWatching().count == 1)

        let tRemoteDelete = clock.now()
        #expect(tRemoteDelete > tRewatch)
        store.mergeRemote(progress: [], remoteDeletions: ["m1": tRemoteDelete])
        #expect(store.continueWatching().isEmpty)
    }
}

struct FocusNeighborTests {
    @Test func picksRightNeighborWhenRemovingFirstOrMiddleItem() {
        #expect(FocusNeighbor.nearestRemainingID(in: ["a", "b", "c"], removing: "a") == "b")
        #expect(FocusNeighbor.nearestRemainingID(in: ["a", "b", "c"], removing: "b") == "c")
    }

    @Test func picksLeftNeighborWhenRemovingLastItem() {
        #expect(FocusNeighbor.nearestRemainingID(in: ["a", "b", "c"], removing: "c") == "b")
    }

    @Test func returnsNilWhenRemovingOnlyRemainingItem() {
        #expect(FocusNeighbor.nearestRemainingID(in: ["a"], removing: "a") == nil)
    }

    @Test func handlesReturningAfterMultipleRemovalsAcrossNavigation() {
        #expect(FocusNeighbor.nearestRemaining(oldIDs: ["a", "b", "c", "d"], newIDs: ["a", "d"], removedID: "b") == "d")
        #expect(FocusNeighbor.nearestRemaining(oldIDs: ["a", "b", "c"], newIDs: ["a"], removedID: "c") == "a")
    }
}
