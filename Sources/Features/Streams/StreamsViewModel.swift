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
    private(set) var state: LoadState = .idle
    var filter: SourceFilter = .playableOnly

    @ObservationIgnored private let service: MediaProviding

    init(service: MediaProviding = MediaService(), initialStreams: [StreamItem]? = nil) {
        self.service = service
        if let initialStreams {
            self.streams = initialStreams
            self.state = .loaded
        }
    }

    var playableCount: Int { streams.filter(\.isPlayable).count }

    var displayedStreams: [StreamItem] {
        switch filter {
        case .playableOnly: streams.filter(\.isPlayable)
        case .all: streams
        }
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
        let fetched = await service.fetchStreams(type: type, id: videoID, extensionBaseURLs: extensions)
        streams = StreamRanker.rank(fetched, device: .current)
        state = .loaded
    }
}
