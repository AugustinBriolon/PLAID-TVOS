import Foundation
import Observation

enum SourceFilter: String, CaseIterable, Identifiable {
    case playableOnly
    case all

    var id: String { rawValue }
}

@MainActor
@Observable
final class StreamsViewModel {
    private(set) var streams: [StreamItem] = []
    /// Playable sources (per `filter`), ranked and put into words.
    private(set) var rows: [SourcePresentation] = []
    private(set) var state: LoadState = .idle
    var filter: SourceFilter = .playableOnly
    var facet: SourceFacet = .all

    @ObservationIgnored private let service: MediaProviding
    @ObservationIgnored private var prefetched: [StreamItem]?
    @ObservationIgnored private var largestSize: Int64 = 0
    /// What this device plays; injected in tests so the ranking does not depend on the Apple TV they run on.
    @ObservationIgnored private let device: DeviceCapabilities?
    /// The profile's preferred audio: sources in it come first (nil in tests that check other criteria).
    @ObservationIgnored private let audioLanguage: String?

    init(service: MediaProviding = MediaService(), initialStreams: [StreamItem]? = nil, device: DeviceCapabilities? = nil,
         audioLanguage: String? = nil) {
        self.service = service
        prefetched = initialStreams
        self.device = device
        self.audioLanguage = audioLanguage
    }

    var playableCount: Int { streams.filter(\.isPlayable).count }

    var displayedStreams: [StreamItem] {
        switch filter {
        case .playableOnly: streams.filter(\.isPlayable)
        case .all: streams
        }
    }

    var visibleRows: [SourcePresentation] { rows.filter(facet.includes) }

    /// The iPhone's filters (`SourceFilters`); the Apple TV keeps its quick `facet`.
    var filters = SourceFilters()

    /// How many sources each choice would list, under the other filters: a choice that lists nothing is not offered.
    func count(_ change: (inout SourceFilters) -> Void) -> Int {
        var trial = filters
        change(&trial)
        return trial.apply(to: rows).shown.count
    }

    /// Filters worth offering: each resolution present, French audio, only when they actually split the list.
    var facets: [(facet: SourceFacet, count: Int)] {
        let candidates: [SourceFacet] = [.all] + [.uhd, .fullHD, .hd720, .sd].map(SourceFacet.resolution) + [.french]
        let counted = candidates.map { facet in (facet: facet, count: rows.filter(facet.includes).count) }
            .filter { $0.count > 0 && ($0.facet == .all || $0.count < rows.count) }
        return counted.count > 1 ? counted : []
    }

    /// The best-ranked source, worth a "Recommandée" mark when there is a choice.
    var recommendedID: String? { rows.count > 1 ? rows.first?.id : nil }

    /// Bar length for a size, on a square-root scale: 1 GB next to 60 GB stays visible.
    func sizeFraction(_ row: SourcePresentation) -> Double {
        guard let size = row.release.sizeBytes, largestSize > 0 else { return 0 }
        return (Double(size) / Double(largestSize)).squareRoot()
    }

    var noticeSummary: String? {
        var seen = Set<String>()
        let notices = streams.filter(\.isNotice)
            .map(\.fullDescription)
            .filter { !$0.isEmpty && seen.insert($0).inserted }
        return notices.isEmpty ? nil : notices.joined(separator: "\n")
    }

    func load(type: MediaType, videoID: String, extensions: [String], forceRefresh: Bool = false) async {
        if !forceRefresh && state == .loaded { return }
        state = .loading
        let fetched: [StreamItem]
        if !forceRefresh, let prefetched {
            fetched = prefetched
        } else {
            fetched = await service.fetchStreams(type: type, id: videoID, extensionBaseURLs: extensions)
        }
        let device = self.device ?? .current
        let audioLanguage = self.audioLanguage
        let keepsUnplayable = filter == .all
        // Parsing hundreds of release names would hitch the focus engine on an Apple TV HD: off the main actor.
        let (ranked, presented) = await Task.detached(priority: .userInitiated) {
            let ranked = StreamRanker.rankWithReleases(fetched, device: device, audioLanguage: audioLanguage)
            let presented = ranked
                .filter { keepsUnplayable || $0.stream.isPlayable }
                .map { SourcePresentation(stream: $0.stream, release: $0.release, decodesHEVC: device.decodesHEVC) }
            return (ranked.map(\.stream), presented)
        }.value
        streams = ranked
        rows = presented
        largestSize = rows.compactMap(\.release.sizeBytes).max() ?? 0
        if !facets.contains(where: { $0.facet == facet }) { facet = .all }
        state = .loaded
    }
}
