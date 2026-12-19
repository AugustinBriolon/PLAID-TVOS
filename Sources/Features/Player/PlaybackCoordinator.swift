import Foundation
import Observation

/// Optional track prefs for offline downloads (otherwise the player uses AppPreferences).
struct PlaybackTrackPreferences: Equatable, Sendable {
    var audioLanguage: String
    var subtitleLanguage: String
    var subtitleMode: SubtitlePreferenceMode
}

/// One playback: a title (and episode), the ordered streams to try, and where to resume.
struct PlaybackSession: Identifiable, Equatable {
    let id = UUID()
    let item: MediaItem
    let video: VideoItem?
    let episodes: [VideoItem]
    let candidates: [StreamItem]
    let resumePosition: Double?
    var trackPreferences: PlaybackTrackPreferences? = nil

    var videoID: String { video?.id ?? item.id }
    /// Not one still to come: its sources do not exist yet, and opening it only ended on an error.
    var nextEpisode: VideoItem? { video.flatMap { episodes.episode(after: $0) }.flatMap { $0.hasAired() ? $0 : nil } }
    var subtitle: String? { video.map { "\($0.code) · \($0.cleanName ?? "Épisode \($0.episodeNumber)")" } }
}

/// Resolves "Lecture" into a playable session (best stream, resume point, next episode) and records progress.
@MainActor
@Observable
final class PlaybackCoordinator {
    private(set) var session: PlaybackSession?
    /// Item id of a direct link played from the debug launch argument (focus audit, ADR 0032).
    static let testLinkItemID = "debug:link"
    /// The title whose streams are being looked up, between the click on "Lecture" and the player opening.
    private(set) var resolvingItem: MediaItem?
    @ObservationIgnored private var resolveToken = 0
    /// Release group of the source playing now; the next episode prefers the same one.
    @ObservationIgnored private var playingBingeGroup: String?
    /// The next episode's sources, looked up while the credits play so « Épisode suivant » starts at once.
    @ObservationIgnored private var prefetched: (videoID: String, candidates: [StreamItem], at: Date)?
    @ObservationIgnored private var prefetchTask: Task<Void, Never>?
    @ObservationIgnored private var prefetchingVideoID: String?
    @ObservationIgnored private var episodeListTask: Task<Void, Never>?
    /// Where the source that just started was asked to resume, until its first saved position says where it did.
    @ObservationIgnored private var askedResume: (position: Double, at: Date)?
    /// The resume point of a source that started from the beginning instead: kept until the viewer is past it.
    @ObservationIgnored private var heldResume: Double?
    /// Stream links can expire (debrid links last hours): an older lookup is done again.
    private static let prefetchLifetime: TimeInterval = 600
    var isResolving: Bool { resolvingItem != nil }
    var errorMessage: String?
    /// What the last « Lecture » asked for, so « Réessayer » after a failure asks the extensions again.
    @ObservationIgnored private var lastPlay: (item: MediaItem, video: VideoItem?, episodes: [VideoItem]?, preferred: StreamItem?)?
    var canRetry: Bool { lastPlay != nil }

    @ObservationIgnored private let service: MediaProviding
    @ObservationIgnored private let extensions: ExtensionStore
    @ObservationIgnored private let library: LibraryStore
    @ObservationIgnored private let device: DeviceCapabilities
    /// The profile's preferred audio, read at each lookup: sources in it come first.
    @ObservationIgnored private let audioLanguage: @MainActor () -> String?

    /// Funnel steps (ADR 0056), wired to the Worker by the apps; nothing is sent from tests.
    @ObservationIgnored var onFirstPlay: () -> Void = {}
    /// Receives the failure's short code (`PlaybackFailure.code`).
    @ObservationIgnored var onPlaybackFailed: (String) -> Void = { _ in }
    /// « Lire sur… » (ADR 0084): whether the request `id` really started, or the message the viewer saw instead.
    @ObservationIgnored var onCastOutcome: (_ id: String, _ started: Bool, _ message: String?) -> Void = { _, _, _ in }
    /// The handed-over request playing now, until its outcome is reported. Leaving the player before it started
    /// reports nothing: the phone then stops waiting on its own.
    @ObservationIgnored private var castID: String?
    /// What the last link answers once the player gave up; replaced in tests.
    @ObservationIgnored var probeLink: (URL) async -> LinkProbe = LinkProbe.probe
    /// What the extensions answered for the lookup in progress, to explain an empty result.
    @ObservationIgnored private var lastLookup = StreamLookup(streams: [])
    @ObservationIgnored private var lastLookupVideoID: String?

    init(service: MediaProviding, extensions: ExtensionStore, library: LibraryStore, device: DeviceCapabilities? = nil,
         audioLanguage: @escaping @MainActor () -> String? = { AppPreferences.shared.preferredAudioLanguage }) {
        self.service = service
        self.extensions = extensions
        self.library = library
        self.device = device ?? .current
        self.audioLanguage = audioLanguage
    }

    /// Plays `video` (or, for a series without one, the resume/first episode). `preferred` comes from the source picker.
    /// `startAt` overrides the saved resume point: a « Lire sur… » from another screen opens at its second (ADR 0060).
    /// `keepsPlayer`: the next episode loads inside the open player (its engine is already stopped). Closing the
    /// session first dismissed the Apple TV player onto the episode list while the sources were looked up.
    func play(item: MediaItem, video: VideoItem? = nil, episodes: [VideoItem]? = nil, preferred: StreamItem? = nil,
              startAt: Double? = nil, keepsPlayer: Bool = false) async {
        guard !isResolving else { return }
        if session != nil, !keepsPlayer, let confirmReplacing {
            guard await confirmReplacing(item), !isResolving else { return }
        }
        lastPlay = (item, video, episodes, preferred)
        // Drop any prior session first so a new PlayerView cannot overlap a live VLC instance.
        if session != nil, !keepsPlayer { close() }
        resolveToken += 1
        let token = resolveToken
        resolvingItem = item
        // `close()` during the search cancels it: its result must not open a player the viewer just left.
        defer { if token == resolveToken { resolvingItem = nil } }

        var allEpisodes = episodes ?? []
        if item.type == .series, episodes == nil {
            allEpisodes = (try? await service.fetchDetails(type: .series, id: item.id).videos) ?? []
            guard token == resolveToken else { return }
            // An entry saved under the former numbering moves first (ADR 0048), or it would start from zero.
            library.adoptRenamedEpisodes(allEpisodes)
        }
        let target = item.type == .series
            ? (video ?? library.resumeEntry(forTitle: item.id)?.video).map { allEpisodes.current($0) }
                ?? library.nextUp(in: allEpisodes) ?? allEpisodes.firstEpisode
            : video
        if item.type == .series, target == nil {
            return fail("Aucun épisode disponible pour cette série.")
        }

        let videoID = target?.id ?? item.id
        // A tap during the lookup waits for it rather than asking the extensions twice.
        if preferred == nil, prefetchingVideoID == videoID { await prefetchTask?.value }
        guard token == resolveToken else { return }
        var candidates: [StreamItem]
        if let preferred {
            candidates = [preferred]
        } else if let prefetched, prefetched.videoID == videoID, !prefetched.candidates.isEmpty,
                  Date().timeIntervalSince(prefetched.at) < Self.prefetchLifetime {
            candidates = prefetched.candidates
        } else {
            // « Épisode suivant » keeps the player's release group; a resume takes the last episode watched's group.
            let group = keepsPlayer ? playingBingeGroup : seriesChoice(itemID: item.id, videoID: videoID)?.bingeGroup
            candidates = await lookUpCandidates(type: item.type, videoID: videoID, bingeGroup: group)
        }
        prefetched = nil
        guard token == resolveToken else { return }
        guard !candidates.isEmpty else {
            return fail(.noCandidates(lastLookup, extensionCount: extensions.activeURLs.count))
        }

        let resume = startAt ?? library.resumePosition(for: videoID)
        session = PlaybackSession(
            item: item, video: target, episodes: allEpisodes,
            candidates: candidates, resumePosition: resume
        )
    }

    #if DEBUG
    /// The link every episode of the test series plays: lookups answer with it instead of asking the extensions.
    @ObservationIgnored private var testSeriesLink: String?

    /// `PLAID_DEBUG_ANY_SOURCE`: every title plays this link, so a real « Reprendre la lecture » card can be checked
    /// in a simulator without an extension. Unlike the test series, progress is saved under the real title.
    func answerEveryLookup(with link: String) { testSeriesLink = link }

    /// A three-episode test series on one link, the third not aired yet, to check « Épisode suivant » without an
    /// extension (Debug builds only). Never written to the library: it plays under `testLinkItemID`.
    func playTestSeries(link: String, startAt: Double) async {
        testSeriesLink = link
        let item = MediaItem(id: Self.testLinkItemID, name: "Série de test", type: .series)
        let episodes = [
            VideoItem(id: "test:1:1", name: "Le début", season: 1, number: 1, released: "2020-01-01"),
            VideoItem(id: "test:1:2", name: "La suite", season: 1, number: 2, released: "2020-01-08"),
            VideoItem(id: "test:1:3", name: "À venir", season: 1, number: 3, released: "2999-01-01"),
        ]
        await play(item: item, video: episodes[0], episodes: episodes, preferred: StreamItem(name: "Test", url: link),
                   startAt: startAt > 0 ? startAt : nil)
    }
    #endif

    /// Plays what another screen handed over: its source, its second, its audio and subtitles.
    func play(_ cast: CastRequest) async {
        if session != nil {
            if let confirmReplacing, !(await confirmReplacing(cast.item)) { return }
            close()
        }
        castID = cast.id
        let videoID = cast.video?.id ?? cast.item.id
        library.rememberPlayback(for: videoID) { choice in
            choice.sourceKey = cast.stream.sourceKey
            if let audio = cast.audioTitle { choice.audioTitle = audio }
            if let subtitle = cast.subtitleTitle { choice.subtitleTitle = subtitle }
            if let off = cast.subtitlesOff { choice.subtitlesOff = off }
        }
        await play(item: cast.item, video: cast.video, preferred: cast.stream, startAt: cast.startPosition)
    }

    /// The playable streams of a title or episode, best first.
    /// `bingeGroup`: the release group of the episode just watched, when looking up the next one.
    private func lookUpCandidates(type: MediaType, videoID: String, bingeGroup: String? = nil) async -> [StreamItem] {
        #if DEBUG
        if let link = testSeriesLink { return [StreamItem(name: "Test", url: link)] }
        #endif
        let lookup = await service.lookUpStreams(type: type, id: videoID, extensionBaseURLs: extensions.activeURLs)
        lastLookup = lookup
        lastLookupVideoID = videoID
        let streams = lookup.streams
        let language = audioLanguage()
        var candidates = StreamRanker.continuing(
            StreamRanker.playbackCandidates(streams, device: device, audioLanguage: language),
            from: streams, bingeGroup: bingeGroup, audioLanguage: language)
        // Resume on the source used last time: another release may lack the subtitles or the audio chosen then.
        if let key = library.playbackChoice(for: videoID)?.sourceKey,
           let same = streams.first(where: { $0.isPlayable && $0.sourceKey == key }) {
            candidates = [same] + candidates.filter { $0.id != same.id }
        }
        return candidates
    }

    /// Every source of what `session` plays, ranked: the last lookup when it was for it, else the extensions again
    /// (a source picked by hand skips the lookup).
    func rankedStreams(for session: PlaybackSession) async -> [(stream: StreamItem, release: ReleaseInfo)] {
        let streams = lastLookupVideoID == session.videoID
            ? lastLookup.streams
            : await service.lookUpStreams(type: session.item.type, id: session.videoID, extensionBaseURLs: extensions.activeURLs).streams
        return StreamRanker.rankWithReleases(streams, device: device, audioLanguage: audioLanguage())
    }

    /// Looks up the next episode's sources in the background while the credits play (ADR 0054).
    func prefetchNextEpisode() {
        guard let current = session, let next = current.nextEpisode, prefetchTask == nil,
              prefetched?.videoID != next.id else { return }
        prefetchingVideoID = next.id
        prefetchTask = Task { [weak self] in
            guard let self else { return }
            let candidates = await self.lookUpCandidates(type: current.item.type, videoID: next.id,
                                                         bingeGroup: self.playingBingeGroup)
            self.prefetched = (next.id, candidates, Date())
            self.prefetchTask = nil
            self.prefetchingVideoID = nil
        }
    }

    /// Plays a finished offline download from a local file URL.
    func playDownload(
        item: MediaItem,
        video: VideoItem?,
        fileURL: URL,
        episodes: [VideoItem] = [],
        audioLanguage: String,
        subtitleLanguage: String,
        subtitleMode: SubtitlePreferenceMode
    ) {
        guard !isResolving else { return }
        if session != nil, let confirmReplacing {
            Task {
                guard await confirmReplacing(item), !isResolving else { return }
                close()
                playDownload(item: item, video: video, fileURL: fileURL, episodes: episodes, audioLanguage: audioLanguage,
                             subtitleLanguage: subtitleLanguage, subtitleMode: subtitleMode)
            }
            return
        }
        if session != nil { close() }
        let local = StreamItem(name: item.name, title: "Téléchargement", url: fileURL.absoluteString)
        let resume = library.resumePosition(for: video?.id ?? item.id)
        session = PlaybackSession(
            item: item,
            video: video,
            episodes: episodes,
            candidates: [local],
            resumePosition: resume,
            trackPreferences: PlaybackTrackPreferences(
                audioLanguage: audioLanguage,
                subtitleLanguage: subtitleLanguage,
                subtitleMode: subtitleMode
            )
        )
    }

    /// « Réessayer » in the failure alert: the same title, episode and picked source, with fresh links.
    func retryLastPlay() async {
        guard let last = lastPlay else { return }
        errorMessage = nil
        prefetched = nil
        await play(item: last.item, video: last.video, episodes: last.episodes, preferred: last.preferred)
    }

    func playNextEpisode() async {
        guard let current = session, let next = current.nextEpisode else { return }
        await play(item: current.item, video: next, episodes: current.episodes, keepsPlayer: true)
    }

    /// Saves progress; once an episode is finished the next one is queued in "Reprendre la lecture".
    func recordProgress(position: Double, duration: Double) {
        // A bare link played for a test is not a title: it must not appear in "Reprendre la lecture".
        guard let session, session.item.id != Self.testLinkItemID, !holdsResumePoint(at: position) else { return }
        library.updateProgress(item: session.item, video: session.video, position: position, duration: duration)
        guard session.video != nil, library.isWatched(session.videoID) else { return }
        if session.episodes.isEmpty {
            queueNextFromFreshList(session.item)
        } else if let next = library.nextUp(in: session.episodes) {
            library.queueNextEpisode(item: session.item, next: next)
        }
    }

    /// A source without byte ranges ignores the resume position and plays from 0:00: its first second replaced a place
    /// an hour into the film. « Recommencer » comes later than that and still counts.
    private func holdsResumePoint(at position: Double) -> Bool {
        if let asked = askedResume {
            askedResume = nil
            if Date().timeIntervalSince(asked.at) < 3, position < asked.position - LibraryStore.minimumResumeSeconds {
                heldResume = asked.position
            }
        }
        guard let held = heldResume, position < held else {
            heldResume = nil
            return false
        }
        return true
    }

    /// The episode list did not load when the player opened: asked again at the end of the episode, or the series would
    /// leave « Reprendre la lecture » with episodes left to watch.
    private func queueNextFromFreshList(_ item: MediaItem) {
        guard episodeListTask == nil else { return }
        let profileID = library.profileID
        episodeListTask = Task { [weak self] in
            guard let self else { return }
            defer { self.episodeListTask = nil }
            guard let episodes = try? await self.service.fetchDetails(type: .series, id: item.id).videos,
                  self.library.profileID == profileID, let next = self.library.nextUp(in: episodes) else { return }
            self.library.queueNextEpisode(item: item, next: next)
        }
    }

    /// Returns once nothing plays nor is being looked up: a title page under the player asks the extensions then, not
    /// at the same time as the player.
    func waitUntilIdle() async {
        while session != nil || isResolving, !Task.isCancelled { try? await Task.sleep(for: .seconds(1)) }
    }

    /// The source that really started (a fallback may have replaced the first one).
    func rememberSource(_ stream: StreamItem) {
        onFirstPlay()
        reportCast(started: true)
        guard let session, session.item.id != Self.testLinkItemID else { return }
        playingBingeGroup = stream.behaviorHints?.bingeGroup
        heldResume = nil
        askedResume = library.resumePosition(for: session.videoID).map { ($0, Date()) }
        remember(session) { choice in
            choice.sourceKey = stream.sourceKey
            choice.bingeGroup = stream.behaviorHints?.bingeGroup
        }
    }

    /// Subtitle files the extensions offer for the source playing now.
    func externalSubtitles(for stream: StreamItem) async -> [AddonSubtitle] {
        guard let session, session.item.id != Self.testLinkItemID else { return [] }
        return await service.fetchSubtitles(type: session.item.type, id: session.videoID, stream: stream,
                                            extensionBaseURLs: extensions.activeURLs)
    }

    /// The viewer picked a track in the player: the next resume of this title uses it again.
    func rememberTracks(audioTitle: String? = nil, subtitleTitle: String? = nil, subtitlesOff: Bool? = nil) {
        guard let session, session.item.id != Self.testLinkItemID else { return }
        remember(session) { choice in
            if let audioTitle { choice.audioTitle = audioTitle }
            if let subtitlesOff {
                choice.subtitlesOff = subtitlesOff
                choice.subtitleTitle = subtitlesOff ? nil : subtitleTitle
            }
        }
    }

    /// The tracks to start with: this episode's own choice, else the one made on the series' latest episode.
    func rememberedChoice() -> PlaybackChoice? {
        guard let session else { return nil }
        let own = library.playbackChoice(for: session.videoID)
        let series = seriesChoice(itemID: session.item.id, videoID: session.videoID)
        guard let base = own ?? series.map({ PlaybackChoice(updatedAt: $0.updatedAt) }) else { return nil }
        return base.filled(from: series)
    }

    /// The series-wide choice, kept under the series id; nil for a film (its video is the title itself).
    private func seriesChoice(itemID: String, videoID: String) -> PlaybackChoice? {
        itemID == videoID ? nil : library.playbackChoice(for: itemID)
    }

    /// Saves a choice for what plays, and for its series too so the next episode resumed starts the same way.
    private func remember(_ session: PlaybackSession, _ change: (inout PlaybackChoice) -> Void) {
        library.rememberPlayback(for: session.videoID, change)
        if session.video != nil, session.item.id != session.videoID {
            library.rememberPlayback(for: session.item.id) { choice in
                change(&choice)
                choice.sourceKey = nil
            }
        }
    }

    /// Every candidate failed to open or to keep playing. The player closes at once; the alert follows once the
    /// last link has said why (refused, expired, no network, or readable but not by this player).
    /// `notReady`: the last source played a debrid service's « not ready » clip; its link answers, so it is not asked.
    func playbackFailed(lastURL: URL? = nil, interrupted: Bool = false, notReady: Bool = false) {
        session = nil
        resolveToken += 1
        let token = resolveToken
        Task { @MainActor in
            let probe: LinkProbe = if let lastURL, !notReady { await self.probeLink(lastURL) } else { .unknown }
            // Let the player cover finish dismissing: an alert presented in the same turn is dropped.
            try? await Task.sleep(for: .milliseconds(350))
            // Another title started meanwhile: its player must not get this alert.
            guard token == self.resolveToken else { return }
            self.fail(notReady ? .notReady : .playerGaveUp(probe, interrupted: interrupted))
        }
    }

    private func fail(_ failure: PlaybackFailure) {
        onPlaybackFailed(failure.code)
        fail(failure.message)
    }

    /// Called by `close()` while the session is still set: the iPhone's player, which outlives its screen when reduced,
    /// saves the position and stops there. Without it a film started from a page kept the reduced one playing, and
    /// its position was then saved under the new title.
    @ObservationIgnored var onClose: (() -> Void)?
    /// Asked before a title replaces the one playing; false keeps the one playing. The iPhone asks the viewer when the
    /// player is reduced to its bar: a tap on « Lecture » elsewhere would end that film without a word.
    @ObservationIgnored var confirmReplacing: ((MediaItem) async -> Bool)?

    func close() {
        onClose?()
        session = nil
        resolveToken += 1
        resolvingItem = nil
        castID = nil
    }

    private func reportCast(started: Bool, message: String? = nil) {
        guard let id = castID else { return }
        castID = nil
        onCastOutcome(id, started, message)
    }

    private func fail(_ message: String) {
        reportCast(started: false, message: message)
        let hadPlayer = session != nil
        session = nil
        if hadPlayer {
            // Defer so the fullScreenCover can finish dismissing; presenting the alert in the same turn drops it.
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(350))
                self.errorMessage = message
            }
        } else {
            errorMessage = message
        }
    }
}
