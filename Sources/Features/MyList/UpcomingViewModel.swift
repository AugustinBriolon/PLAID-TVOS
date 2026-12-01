import Foundation
import Observation

/// « Prochains épisodes »: the next episode of every series the profile follows (in Ma liste or started).
@MainActor
@Observable
final class UpcomingViewModel {
    private(set) var episodes: [UpcomingEpisode] = []
    @ObservationIgnored private let service: MediaProviding
    @ObservationIgnored private var loadedFor: [String] = []
    /// Followed series asked at most this many: one TMDB request each.
    nonisolated static let limit = 40

    init(service: MediaProviding = MediaService()) {
        self.service = service
    }

    /// The series to follow: Ma liste first, then those in progress, without duplicates.
    nonisolated static func followed(myList: [MediaItem], inProgress: [MediaItem]) -> [MediaItem] {
        var seen = Set<String>()
        return (myList + inProgress).filter { $0.type == .series && seen.insert($0.id).inserted }.prefix(limit).map { $0 }
    }

    func load(series: [MediaItem], today: Date = Date()) async {
        let ids = series.map(\.id)
        guard ids != loadedFor else { return }
        loadedFor = ids
        let found = await service.fetchUpcomingEpisodes(series: series)
        guard ids == loadedFor else { return }
        episodes = UpcomingEpisode.agenda(found, from: today)
    }
}
