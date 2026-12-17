import Foundation
import Observation
#if os(iOS)
import MobileVLCKit
#endif

/// Session logic around the engine: candidate fallback, "no picture" detection, resume,
/// default tracks, progress saving and next episode.
@MainActor
@Observable
final class PlayerController {
    let engine = VLCPlayerEngine()
    private(set) var session: PlaybackSession?
    private(set) var candidateIndex = 0

    @ObservationIgnored private let playback: PlaybackCoordinator
    @ObservationIgnored private let preferences: AppPreferences
    @ObservationIgnored private let language: String
    @ObservationIgnored private var appliedDefaultTracks = false
    @ObservationIgnored private var appliedTrackCounts: [Int] = []
    @ObservationIgnored private var appliedSelection: [Int32]?
    /// The source an extension subtitle was looked up for: once per source, not on every track announcement.
    @ObservationIgnored private var externalSubtitleSource: String?
    @ObservationIgnored private var lastSavedAt: Double = 0
    /// The last save counted the episode as finished (credits reached): a change either way saves at once.
    @ObservationIgnored private var savedAsFinished = false
    @ObservationIgnored private var monitor: Task<Void, Never>?
    @ObservationIgnored private var didClose = false
    @ObservationIgnored private var watchdog = PlaybackWatchdog()
    /// The picture has been frozen for a few seconds while playing: the players show their loader.
    private(set) var isStalled = false
    /// The source in use had started playing before it was dropped: its file is readable, the source stopped.
    @ObservationIgnored private var droppedWhilePlaying = false
    /// The last source dropped was a debrid service's « not ready » clip, not the title.
    @ObservationIgnored private var droppedPlaceholder = false

    /// A file whose video cannot be decoded plays audio only; give up on it after this much playback.
    static let noPictureTimeout: Double = 6
    static let saveInterval: Double = 10
    /// « Regarder le générique »: the card stays away until the viewer goes back before the credits.
    private(set) var upNextDismissed = false
    /// `engine.playedSeconds` when the card appeared: its countdown runs on what the viewer watches from then on.
    private(set) var upNextShownAt: Double?
    /// « Épisode suivant » was chosen: the current episode is stopped and a loader shows until the next one opens.
    private(set) var isAdvancing = false

    init(playback: PlaybackCoordinator, language: String? = nil, preferences: AppPreferences = .shared) {
        self.playback = playback
        self.preferences = preferences
        self.language = language ?? preferences.preferredAudioLanguage
    }

    var nextEpisode: VideoItem? { session?.nextEpisode }

    /// The source being tried or played.
    var currentStream: StreamItem? {
        guard let session, candidateIndex < session.candidates.count else { return nil }
        return session.candidates[candidateIndex]
    }

    /// A short clip a debrid service plays while it fetches the file: never watched, never the next episode.
    /// A downloaded file is what the viewer kept, whatever its length.
    private var playsPlaceholder: Bool {
        // The debug test series may play a short clip on purpose.
        guard let url = currentStream?.playableURL, !url.isFileURL,
              session?.item.id != PlaybackCoordinator.testLinkItemID else { return false }
        return PlaybackWatchdog.isPlaceholder(duration: engine.duration,
                                              runtime: PlaybackWatchdog.runtimeSeconds(session?.item.runtime))
    }

    private var creditsStart: Double { UpNext.creditsStart(duration: engine.duration, chapters: engine.chapters) }
    private var countdown: Double { Double(preferences.upNextCountdown) }
    private var upNextPlan: UpNext.Plan {
        UpNext.plan(duration: engine.duration, chapters: engine.chapters, countdown: countdown)
    }

    /// How full the « Épisode suivant » card is, or nil while it is hidden.
    var upNextProgress: Double? {
        guard nextEpisode != nil, !upNextDismissed, !isAdvancing, let shownAt = upNextShownAt else { return nil }
        return UpNext.progress(plan: upNextPlan, playedSinceShown: engine.playedSeconds - shownAt,
                               currentTime: engine.currentTime, duration: engine.duration, countdown: countdown)
    }

    /// What VoiceOver reads on « Épisode suivant ».
    var upNextCountdownValue: String {
        upNextProgress.map { UpNext.countdownValue($0, countdown: countdown) } ?? ""
    }

    var showsNextEpisode: Bool { upNextProgress != nil }

    func dismissUpNext() { upNextDismissed = true }

    /// « Recommencer » keeps the place it left this many seconds of playback, so a click by mistake costs nothing.
    static let restartUndoWindow: Double = 8
    /// Closer to the start than this, there is no place worth going back to.
    static let restartUndoMinimum: Double = 10

    /// Where « Recommencer » left, while « Revenir à … » is offered.
    private(set) var restartedFrom: Double?
    @ObservationIgnored private var restartedAtPlayed: Double = 0

    /// The position « Revenir à … » goes back to, or nil once the window has passed.
    var restartUndoPosition: Double? {
        Self.restartUndoPosition(from: restartedFrom, playedSinceRestart: engine.playedSeconds - restartedAtPlayed)
    }

    nonisolated static func restartUndoPosition(from position: Double?, playedSinceRestart: Double) -> Double? {
        guard let position, position >= restartUndoMinimum, playedSinceRestart < restartUndoWindow else { return nil }
        return position
    }

    /// « Recommencer » in the controls. A source that cannot seek is opened again from the start: the seek did nothing.
    func restart() {
        restartedFrom = engine.currentTime
        move(to: 0)
        restartedAtPlayed = engine.playedSeconds
    }

    /// « Revenir à … »: back where « Recommencer » left.
    func undoRestart() {
        guard let position = restartUndoPosition else { return }
        restartedFrom = nil
        move(to: position)
    }

    func dismissRestartUndo() { restartedFrom = nil }

    private func move(to position: Double) {
        guard engine.canSeek else { return startCandidate(at: position) }
        engine.seek(to: position)
        engine.play()
    }

    /// « Passer le générique » while the opening titles play; never skipped without a tap.
    var showsSkipOpening: Bool {
        guard let opening = UpNext.opening(duration: engine.duration, chapters: engine.chapters) else { return false }
        // Not in its last seconds: the button would vanish under the finger.
        return opening.contains(engine.currentTime) && opening.upperBound - engine.currentTime > 3
    }

    func skipOpening() {
        guard let opening = UpNext.opening(duration: engine.duration, chapters: engine.chapters) else { return }
        engine.seek(to: opening.upperBound)
    }

    /// The credits show the card; going back before them hides it and resets it, dismissed or not.
    private func updateUpNext() {
        guard nextEpisode != nil, engine.duration > 0 else { return }
        guard engine.currentTime >= upNextPlan.cardAt else {
            upNextShownAt = nil
            upNextDismissed = false
            return
        }
        if upNextShownAt == nil {
            upNextShownAt = engine.playedSeconds
            playback.prefetchNextEpisode()
        }
        if let progress = upNextProgress, progress >= 1 {
            playNextEpisode()
        }
    }

    func load(_ newSession: PlaybackSession) {
        guard newSession.id != session?.id else { return }
        saveProgress(force: true)
        didClose = false
        upNextDismissed = false
        upNextShownAt = nil
        isAdvancing = false
        restartedFrom = nil
        session = newSession
        candidateIndex = 0
        // Pick the tracks the moment playback starts instead of on the next 1 s tick: every
        // millisecond of delay is a subtitle line libVLC has already skipped.
        engine.onPlaying = { [weak self] in
            guard let self else { return }
            if let session = self.session, self.candidateIndex < session.candidates.count {
                self.playback.rememberSource(session.candidates[self.candidateIndex])
            }
            self.applyDefaultTracksIfNeeded()
        }
        engine.onTracksKnown = { [weak self] in self?.applyDefaultTracksIfNeeded() }
        startCandidate(at: newSession.resumePosition)
        monitor?.cancel()
        monitor = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                self?.tick()
            }
        }
    }

    #if os(iOS)
    /// A TV to send the film to once the source just switched to plays (`switchSource`).
    @ObservationIgnored private var pendingCast: (renderer: VLCRendererItem, streamID: String)?

    /// The best source of this film `profile`'s device surely plays, other than this one; nil when there is none.
    func compatibleSource(for profile: CastDeviceProfile) async -> StreamItem? {
        guard let session else { return nil }
        return profile.compatibleSource(in: await playback.rankedStreams(for: session), excluding: currentStream?.id)
    }

    /// Plays `stream` from this second, then sends it to `renderer` as soon as it plays: a TV that cannot show
    /// the source playing gets one it can (« Lire sur »).
    func switchSource(to stream: StreamItem, thenCastTo renderer: VLCRendererItem) {
        guard switchSource(to: stream, for: renderer.name) else { return }
        pendingCast = (renderer, stream.id)
    }

    /// Plays `stream` from this second: a source the TV named `device` can show (AirPlay video then follows by
    /// itself as soon as it plays). False when no film is open.
    @discardableResult
    func switchSource(to stream: StreamItem, for device: String) -> Bool {
        guard let session else { return false }
        let resume = engine.currentTime
        if engine.isCasting { engine.cast(to: nil) }
        var next = PlaybackSession(item: session.item, video: session.video, episodes: session.episodes,
                                   candidates: [stream] + session.candidates.filter { $0.id != stream.id }, resumePosition: resume)
        next.trackPreferences = session.trackPreferences
        CastDiagnostics.shared.note("source switched for « \(device) »: \(stream.release.resolution?.label ?? "?") \(CastMedia(release: stream.release).label)")
        load(next)
        return true
    }
    #endif

    func close() {
        guard !didClose else {
            engine.stop()
            return
        }
        didClose = true
        saveProgress(force: true)
        monitor?.cancel()
        engine.stop()
        playback.close()
    }

    func playNextEpisode() {
        guard !isAdvancing else { return }
        saveProgress(force: true)
        // At once: the credits playing on while the next sources load read as a tap that did nothing.
        isAdvancing = true
        engine.stop(keepsTV: true)
        Task { await playback.playNextEpisode() }
    }

    private func startCandidate(at position: Double?) {
        guard let session, candidateIndex < session.candidates.count else {
            monitor?.cancel()
            engine.stop()
            playback.playbackFailed(lastURL: session?.candidates.last?.playableURL, interrupted: droppedWhilePlaying,
                                    notReady: droppedPlaceholder)
            return
        }
        let candidate = session.candidates[candidateIndex]
        guard let url = candidate.playableURL else {
            monitor?.cancel()
            engine.stop()
            playback.playbackFailed()
            return
        }
        watchdog.reset()
        isStalled = false
        appliedDefaultTracks = false
        appliedSelection = nil
        lastSavedAt = position ?? 0
        savedAsFinished = false
        engine.mediaTitle = [session.item.name, session.subtitle].compactMap { $0 }.joined(separator: " · ")
        engine.mediaArtworkURL = session.item.posterURL
        engine.open(url, startAt: position, options: candidate.behaviorHints?.proxyHeaders?.playerOptions ?? [])
    }

    /// Slow to open: when the link itself answers an error or the network is gone, waiting longer is pointless.
    private func skipCandidateIfRefused() {
        guard let session, candidateIndex < session.candidates.count,
              let url = session.candidates[candidateIndex].playableURL else { return }
        let (sessionID, index) = (session.id, candidateIndex)
        Task { @MainActor [weak self] in
            guard let self else { return }
            let probe = await self.playback.probeLink(url)
            guard self.session?.id == sessionID, self.candidateIndex == index, self.engine.phase == .opening else { return }
            if probe != .reachable && probe != .unknown { self.fallBackToNextCandidate() }
        }
    }

    private func fallBackToNextCandidate(interrupted: Bool = false, placeholder: Bool = false) {
        droppedWhilePlaying = interrupted
        droppedPlaceholder = placeholder
        // A clip's second means nothing in the film.
        let resumeAt = engine.currentTime > 0 && !placeholder ? engine.currentTime : session?.resumePosition
        candidateIndex += 1
        startCandidate(at: resumeAt)
    }

    private func tick() {
        switch engine.phase {
        case .failed:
            fallBackToNextCandidate()
        case .opening:
            // A TV playing the phone's stream has its own deadline for one that never comes; counting its restarts
            // here closed the player after a few jumps.
            if engine.isOnRemoteVideo { break }
            // A link that never opens used to leave the loader up for good.
            switch watchdog.opening() {
            case .giveUp: fallBackToNextCandidate()
            case .stalled: skipCandidateIfRefused()
            case .fine: break
            }
        case .ended:
            if playsPlaceholder {
                fallBackToNextCandidate(placeholder: true)
                return
            }
            saveProgress(force: true)
            // Cut by the server long before the end: not a finished episode, so no « vu » and no next episode.
            if PlaybackWatchdog.endedEarly(currentTime: engine.currentTime, duration: engine.duration) {
                fallBackToNextCandidate(interrupted: true)
                return
            }
            nextEpisode == nil ? close() : playNextEpisode()
        case .playing:
            if playsPlaceholder {
                fallBackToNextCandidate(placeholder: true)
                return
            }
            if engine.playedSeconds >= Self.noPictureTimeout && !engine.hasVideoOutput && engine.expectsPicture {
                fallBackToNextCandidate()
                return
            }
            // Casting keeps its own clock on the receiver: no freeze detection there.
            let verdict = engine.playsElsewhere ? .fine : watchdog.playing(at: engine.currentTime)
            isStalled = verdict != .fine
            if verdict == .giveUp {
                fallBackToNextCandidate(interrupted: true)
                return
            }
            applyDefaultTracksIfNeeded()
            saveProgress(force: false)
            updateUpNext()
            #if os(iOS)
            // The source switched to for a TV plays: its length is known, the whole-film stream can go.
            if let pending = pendingCast, engine.duration > 0 {
                pendingCast = nil
                if currentStream?.id == pending.streamID { engine.cast(to: pending.renderer) }
            }
            #endif
        case .paused:
            watchdog.paused()
            isStalled = false
            // A seek back while paused still hides the card.
            updateUpNext()
        default:
            break
        }
    }

    /// What « Lire sur… » hands to another screen: this source at this second, with these tracks (ADR 0060).
    var castRequest: CastRequest? {
        guard let session, candidateIndex < session.candidates.count else { return nil }
        let audio = engine.audioTracks.filter { $0.id >= 0 }
        let subtitles = engine.subtitleTracks.filter { $0.id >= 0 }
        return CastRequest(
            item: session.item, video: session.video, stream: session.candidates[candidateIndex],
            position: engine.currentTime,
            audioTitle: TrackDisplay.titles(for: audio)[engine.selectedAudioID],
            subtitleTitle: TrackDisplay.titles(for: subtitles)[engine.selectedSubtitleID],
            subtitlesOff: engine.selectedSubtitleID < 0)
    }

    /// The viewer's pick in the track panel: applied, and remembered for the next resume of this title.
    func chooseAudio(_ id: Int32) {
        engine.selectAudio(id)
        let shown = engine.audioTracks.filter { $0.id >= 0 }
        playback.rememberTracks(audioTitle: TrackDisplay.titles(for: shown)[id])
    }

    func chooseSubtitle(_ id: Int32) {
        engine.selectSubtitle(id)
        let shown = engine.subtitleTracks.filter { $0.id >= 0 }
        playback.rememberTracks(subtitleTitle: TrackDisplay.titles(for: shown)[id], subtitlesOff: id < 0)
    }

    /// « Plus tôt » / « Plus tard »: one step of the subtitle offset.
    func moveSubtitleDelay(by steps: Int) {
        engine.setSubtitleDelay(SubtitleDelay.moved(engine.subtitleDelay, by: steps))
    }

    private func applyDefaultTracksIfNeeded() {
        guard !engine.audioTracks.isEmpty else { return }
        let known = [engine.audioTracks.count, engine.subtitleTracks.count]
        if appliedDefaultTracks {
            // libVLC can announce subtitle tracks after the audio ones: choose again while the film has barely started,
            // unless the viewer already picked something else.
            let untouched = appliedSelection.map { $0 == [engine.selectedAudioID, engine.selectedSubtitleID] } ?? false
            guard known != appliedTrackCounts, engine.playedSeconds < 5, untouched else { return }
        }
        appliedDefaultTracks = true
        appliedTrackCounts = known
        let prefs = session?.trackPreferences
        let audioLang = prefs?.audioLanguage ?? preferences.preferredAudioLanguage
        let subLang = prefs?.subtitleLanguage ?? preferences.preferredSubtitleLanguage
        let subMode = prefs?.subtitleMode ?? preferences.subtitleMode
        // What this profile chose last time on this title wins over the general preferences (ADR 0041).
        let remembered = prefs == nil ? playback.rememberedChoice() : nil

        let audio = TrackSelector.track(titled: remembered?.audioTitle, in: engine.audioTracks)
            ?? TrackSelector.preferredAudio(engine.audioTracks, language: audioLang)
        if let audio, audio.id != engine.selectedAudioID { engine.selectAudio(audio.id) }
        let subtitleID: Int32
        if remembered?.subtitlesOff == true {
            subtitleID = -1
        } else if let chosen = TrackSelector.track(titled: remembered?.subtitleTitle, in: engine.subtitleTracks) {
            subtitleID = chosen.id
        } else {
            subtitleID = TrackSelector.preferredSubtitle(
                engine.subtitleTracks, audio: audio, mode: subMode, language: subLang, audioLanguage: audioLang
            )?.id ?? -1
        }
        engine.selectSubtitle(subtitleID)
        appliedSelection = [audio?.id ?? engine.selectedAudioID, subtitleID]
        if subtitleID < 0, remembered?.subtitlesOff != true {
            addExternalSubtitleIfNeeded(audio: audio, mode: subMode, language: subLang, audioLanguage: audioLang)
        }
    }

    /// No embedded subtitle in the viewer's language: one from an extension, once per source.
    private func addExternalSubtitleIfNeeded(audio: MediaTrack?, mode: SubtitlePreferenceMode, language: String, audioLanguage: String) {
        guard let session, candidateIndex < session.candidates.count else { return }
        let stream = session.candidates[candidateIndex]
        guard externalSubtitleSource != stream.id else { return }
        externalSubtitleSource = stream.id
        let embedded = engine.subtitleTracks
        Task { [weak self] in
            guard let self else { return }
            let offered = await self.playback.externalSubtitles(for: stream)
            guard self.session?.id == session.id, self.engine.selectedSubtitleID < 0,
                  let pick = TrackSelector.externalSubtitle(offered, embedded: embedded, audio: audio, mode: mode,
                                                            language: language, audioLanguage: audioLanguage),
                  let url = URL(string: pick.url) else { return }
            self.engine.addSubtitle(url)
        }
    }

    private func saveProgress(force: Bool) {
        guard engine.duration > 0, engine.currentTime > 0, !playsPlaceholder else { return }
        let position = UpNext.savedPosition(currentTime: engine.currentTime, duration: engine.duration, creditsStart: creditsStart)
        let reachedCredits = position == engine.duration
        // Entering the credits saves at once: closing the player there must find the episode seen.
        guard force || reachedCredits != savedAsFinished || abs(engine.currentTime - lastSavedAt) >= Self.saveInterval else { return }
        lastSavedAt = engine.currentTime
        savedAsFinished = reachedCredits
        playback.recordProgress(position: position, duration: engine.duration)
    }
}
