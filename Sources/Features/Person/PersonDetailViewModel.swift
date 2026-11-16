import Foundation
import Observation

public enum PersonFilter: String, CaseIterable, Identifiable, Sendable {
    case all = "Tout"
    case movies = "Films"
    case series = "Séries"

    public var id: String { rawValue }
}

@MainActor
@Observable
final class PersonDetailViewModel {
    let member: CastMember
    private(set) var detail: PersonDetail?
    private(set) var state: LoadState = .idle
    var selectedFilter: PersonFilter = .all

    @ObservationIgnored private let service: MediaProviding
    @ObservationIgnored private var loadTask: Task<Void, Never>?

    init(member: CastMember, service: MediaProviding = MediaService()) {
        self.member = member
        self.service = service
    }

    var name: String { detail?.name ?? member.name }
    var biography: String? { detail?.biography }
    var birthday: String? { detail?.birthday.flatMap(Self.longDate) }
    /// The photo the page opened with stays: the details name another crop of it, and swapping made the portrait jump.
    var photoURL: URL? { member.photoURL ?? detail?.photoURL }

    var allCredits: [PersonCredit] { detail?.credits ?? [] }

    var movies: [PersonCredit] {
        allCredits.filter { $0.type == .movie }
    }

    var series: [PersonCredit] {
        allCredits.filter { $0.type == .series }
    }

    var filteredCredits: [PersonCredit] {
        switch selectedFilter {
        case .all: return allCredits
        case .movies: return movies
        case .series: return series
        }
    }

    var totalCount: Int { allCredits.count }
    var movieCount: Int { movies.count }
    var seriesCount: Int { series.count }

    /// "1970-09-01" → "1 septembre 1970"; nil when TMDB sends something else.
    static func longDate(_ isoDay: String) -> String? {
        let style = Date.ISO8601FormatStyle(timeZone: .gmt).year().month().day()
        guard let date = try? Date(isoDay, strategy: style) else { return nil }
        return date.formatted(Date.FormatStyle(locale: Locale(identifier: "fr_FR"), timeZone: .gmt).day().month(.wide).year())
    }

    func loadIfNeeded() async {
        if state == .idle || state.isFailure {
            loadTask = Task { await load() }
        }
        await loadTask?.value
    }

    private func load() async {
        state = .loading
        guard let personID = Int(member.id) else {
            state = .failed("Identifiant d'acteur invalide")
            return
        }

        let prefs = AppPreferences.shared
        if let personDetail = await service.fetchPerson(personID: personID, language: prefs.metadataLanguage) {
            detail = personDetail
            state = .loaded
        } else {
            state = .failed("Impossible de charger la filmographie de cet acteur.")
        }
    }
}
