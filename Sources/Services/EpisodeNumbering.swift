import Foundation

/// Stream add-ons find an episode by its IMDb numbering (`tt…:season:episode`), the one Stremio's catalog Cinemeta
/// uses. TMDB sometimes numbers a series differently: Hell's Paradise has one 25-episode season on TMDB and two
/// seasons of 13 and 12 on IMDb, so « S1E14 » found nothing (ADR 0048). When the two disagree, episodes take
/// Cinemeta's numbering and keep TMDB's localized titles, summaries and stills, matched by air date.
public enum EpisodeNumbering {
    /// Cinemeta's episodes of a series, numbered as the add-ons expect, or nil when it does not know it.
    public static func cinemetaEpisodes(imdbID: String, session: URLSession = .shared) async -> [VideoItem]? {
        guard let url = URL(string: "https://v3-cinemeta.strem.io/meta/series/\(imdbID).json"),
              let (data, response) = try? await session.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let payload = try? JSONDecoder().decode(CinemetaPayload.self, from: data) else { return nil }
        let episodes = payload.meta.videos.compactMap { video -> VideoItem? in
            guard let season = video.season, let number = video.number ?? video.episode,
                  video.id == "\(imdbID):\(season):\(number)" else { return nil }
            return VideoItem(id: video.id, name: video.name, season: season, number: number, episode: number,
                             overview: video.overview ?? video.description, thumbnail: video.thumbnail,
                             released: video.released.map { String($0.prefix(10)) })
        }
        return episodes.isEmpty ? nil : episodes
    }

    /// TMDB's episodes when their numbering matches Cinemeta's; otherwise Cinemeta's numbering with TMDB's text.
    public static func align(tmdb: [VideoItem], cinemeta: [VideoItem]?) -> [VideoItem] {
        guard let cinemeta, !cinemeta.isEmpty else { return tmdb }
        let key = { (video: VideoItem) in "\(video.season):\(video.episodeNumber)" }
        let regular = { (videos: [VideoItem]) in Set(videos.filter { $0.season > 0 }.map(key)) }
        guard regular(tmdb) != regular(cinemeta) else { return tmdb }

        // Regular episodes match regular ones and specials specials: a special often airs the day a season starts.
        var unused = tmdb
        return chronological(cinemeta).map { target in
            let candidates = unused.indices.filter { (unused[$0].season == 0) == (target.season == 0) }
            guard let match = candidates.first(where: { sameDay(unused[$0].released, target.released) }) else { return target }
            let source = unused.remove(at: match)
            return VideoItem(id: target.id, name: source.cleanName ?? target.name, season: target.season,
                             number: target.number, episode: target.episode, overview: source.overview ?? target.overview,
                             thumbnail: source.thumbnail ?? target.thumbnail, released: target.released ?? source.released,
                             formerID: source.id == target.id ? nil : source.id)
        }
        .sorted { ($0.season, $0.episodeNumber) < ($1.season, $1.episodeNumber) }
    }

    /// Moves the progress of each title in « Reprendre la lecture » to the add-ons' numbering, at launch, so a
    /// series renamed by ADR 0048 resumes on the right episode before its page is opened.
    @MainActor
    public static func migrateProgress(library: LibraryStore, service: MediaProviding) async {
        let series = Dictionary(grouping: library.allProgress.filter { $0.video != nil && $0.item.type == .series }, by: \.item.id)
        for (titleID, _) in series {
            guard let detail = try? await service.fetchDetails(type: .series, id: titleID), let episodes = detail.videos else { continue }
            library.adoptRenamedEpisodes(episodes)
        }
    }

    private static func chronological(_ videos: [VideoItem]) -> [VideoItem] {
        videos.sorted { ($0.released ?? "9999", $0.season, $0.episodeNumber) < ($1.released ?? "9999", $1.season, $1.episodeNumber) }
    }

    /// Air dates one day apart are the same broadcast: Cinemeta keeps the UTC date, TMDB the local one.
    static func sameDay(_ left: String?, _ right: String?) -> Bool {
        guard let left = day(left), let right = day(right) else { return false }
        return abs(left.timeIntervalSince(right)) <= 86_400
    }

    private static func day(_ text: String?) -> Date? {
        guard let text, text.count >= 10 else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: String(text.prefix(10)))
    }
}

private struct CinemetaPayload: Decodable {
    struct Meta: Decodable { let videos: [Video] }
    struct Video: Decodable {
        let id: String
        let name: String?
        let season: Int?
        let number: Int?
        let episode: Int?
        let overview: String?
        let description: String?
        let thumbnail: String?
        let released: String?
    }
    let meta: Meta
}
