import Foundation

/// The lists a home page showed last, kept on disk so the next launch shows a full page at once and replaces it as
/// soon as the catalogs answer (ADR 0100). The copy is the catalog's, not the viewer's: nothing of a profile is in it.
struct HomeSnapshotStore {
    struct Snapshot: Codable {
        let savedAt: Date
        /// The rows' titles when it was saved: a page whose rows changed with an update does not use an old copy.
        let rows: [String]
        let lists: [[MediaItem]]
        let daily: [MediaItem]
    }

    /// Older than this, the page waits for the catalogs as before: a day-old « Top 10 aujourd'hui » is yesterday's.
    static let lifetime: TimeInterval = 24 * 3600
    static let standard = HomeSnapshotStore(
        directory: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("HomeSnapshots"))

    let directory: URL

    private func file(scope: MediaType?, language: String) -> URL {
        directory.appendingPathComponent("\(scope?.rawValue ?? "home")-\(language).json")
    }

    func read(scope: MediaType?, language: String, rows: [String], now: Date = Date()) -> Snapshot? {
        guard let data = try? Data(contentsOf: file(scope: scope, language: language)),
              let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data),
              snapshot.rows == rows, snapshot.lists.count == rows.count,
              now.timeIntervalSince(snapshot.savedAt) < Self.lifetime, now >= snapshot.savedAt.addingTimeInterval(-60) else { return nil }
        return snapshot
    }

    func write(scope: MediaType?, language: String, rows: [String], lists: [[MediaItem]], daily: [MediaItem], now: Date = Date()) {
        guard let data = try? JSONEncoder().encode(Snapshot(savedAt: now, rows: rows, lists: lists, daily: daily)) else { return }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: file(scope: scope, language: language), options: .atomic)
    }
}
