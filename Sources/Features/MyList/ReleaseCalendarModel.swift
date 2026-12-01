import Foundation
import Observation

/// The release calendar: every film and series of Ma liste (and the series in progress), at the dates TMDB gives.
/// Shows what it already knows at once and fills in as answers come, so opening it is never a wait.
@MainActor
@Observable
final class ReleaseCalendarModel {
    private(set) var entries: [CalendarEntry] = []
    private(set) var isLoading = false
    /// Titles TMDB could not answer for this time, kept to say so instead of showing a calendar that looks complete.
    private(set) var missingCount = 0

    @ObservationIgnored private let service: MediaProviding
    @ObservationIgnored private var store: ReleaseStore?
    @ObservationIgnored private var releases: [String: TitleReleases] = [:]
    @ObservationIgnored private var items: [MediaItem] = []
    @ObservationIgnored private var loadedFor: [String] = []

    /// One TMDB request per title, only for those not kept: this many at most per opening.
    nonisolated static let limit = 120

    init(service: MediaProviding = MediaService()) {
        self.service = service
    }

    /// The titles to follow: Ma liste first, then the series in progress, without duplicates.
    nonisolated static func followed(myList: [MediaItem], inProgress: [MediaItem]) -> [MediaItem] {
        var seen = Set<String>()
        let list = (myList + inProgress.filter { $0.type == .series }).filter { seen.insert($0.id).inserted }
        return Array(list.prefix(limit))
    }

    func load(items: [MediaItem], profileID: UUID, now: Date = Date()) async {
        let ids = items.map(\.id)
        guard ids != loadedFor else { return }
        loadedFor = ids
        self.items = items
        let store = ReleaseStore(profileID: profileID)
        self.store = store
        releases = store.load()
        rebuild()

        let stale = ReleaseStore.stale(items: items, stored: releases, now: now)
        guard !stale.isEmpty else { return }
        isLoading = true
        let fresh = await service.fetchReleases(of: stale)
        guard ids == loadedFor else { return }
        for (id, value) in fresh { releases[id] = value }
        missingCount = stale.filter { fresh[$0.id] == nil && releases[$0.id] == nil }.count
        // Titles leaving the library leave the store too: it never grows past what is followed.
        let kept = Set(ids)
        releases = releases.filter { kept.contains($0.key) }
        store.save(releases)
        isLoading = false
        rebuild()
    }

    private func rebuild() {
        entries = items.flatMap { item in
            releases[item.id].map { ReleaseCalendar.entries(for: item, releases: $0) } ?? []
        }
    }

    /// « Prochains épisodes » on Ma liste: the next month's episodes.
    func upcoming(today: Date) -> [CalendarEntry] { ReleaseCalendar.upcoming(entries, from: today) }
}
