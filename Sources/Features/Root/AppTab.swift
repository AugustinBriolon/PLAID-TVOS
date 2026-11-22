import Foundation

/// Top-level destinations, in rail order.
enum AppTab: CaseIterable, Hashable {
    case home, movies, series, myList, search, settings, profiles

    var title: String {
        switch self {
        case .home: return "Accueil"
        case .movies: return "Films"
        case .series: return "Séries"
        case .myList: return "Ma liste"
        case .search: return "Recherche"
        case .settings: return "Réglages"
        case .profiles: return "Profils"
        }
    }

    /// Filled symbols, as the HIG prefers for navigation: they read from a couch and over artwork.
    var symbol: String {
        switch self {
        case .home: return "house.fill"
        case .movies: return "film.fill"
        case .series: return "play.tv.fill"
        case .myList: return "bookmark.fill"
        case .search: return "magnifyingglass"
        case .settings: return "gearshape.fill"
        case .profiles: return "person.crop.circle.fill"
        }
    }
}
