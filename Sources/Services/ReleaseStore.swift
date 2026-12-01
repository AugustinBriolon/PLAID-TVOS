import Foundation

/// What TMDB said about when the profile's titles come out, kept on the device between launches: a calendar that
/// asked for everything each time it opened would cost eighty requests to look at a month.
struct ReleaseStore: Sendable {
    /// A running series or an unreleased film changes: asked again after this long.
    static let refreshInterval: TimeInterval = 12 * 3600

    private let defaults: UserDefaults
    private let key: String

    init(profileID: UUID, defaults: UserDefaults = AppGroup.defaults) {
        self.defaults = defaults
        self.key = StorageKey.releases(profileID)
    }

    func load() -> [String: TitleReleases] {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([String: TitleReleases].self, from: $0) } ?? [:]
    }

    func save(_ releases: [String: TitleReleases]) {
        if let data = try? JSONEncoder().encode(releases) { defaults.set(data, forKey: key) }
    }

    /// The titles whose dates must be asked again: never seen, or seen long ago and still able to change.
    static func stale(items: [MediaItem], stored: [String: TitleReleases], now: Date) -> [MediaItem] {
        items.filter { !(stored[$0.id]?.isFresh(at: now, interval: refreshInterval) ?? false) }
    }
}
