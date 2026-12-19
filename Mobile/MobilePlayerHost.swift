import Foundation
import Observation

/// The film open on the iPhone, kept apart from the player's screen: reduced, the screen closes and the film plays on
/// (on the TV, or its sound here), with `MobileMiniPlayer` standing for it above the tab bar.
@MainActor
@Observable
final class MobilePlayerHost {
    private(set) var controller: PlayerController?
    private(set) var pictureInPicture: PictureInPicture?
    @ObservationIgnored private var nowPlaying: NowPlaying?
    /// The session the controller loaded: the screen opened again does not load it twice.
    private(set) var loadedSessionID: PlaybackSession.ID?
    /// Where the bar is on screen: the player grows out of it (`ExpandingPlayer`).
    var barFrame: CGRect = .zero
    var isMinimized = false {
        didSet {
            pictureInPicture?.startsByItself = !isMinimized
            nowPlaying?.isReduced = isMinimized
        }
    }

    /// The card just tapped to play, for the player to grow out of (`takeLaunchFrame`).
    @ObservationIgnored private var launch: (frame: CGRect, at: Date)?

    func noteLaunch(from frame: CGRect) { launch = (frame, .now) }

    /// The tapped card's frame, once. Good for two seconds only: a play that never opened (no source, a replacement
    /// refused) must not make a later opening from the bar grow out of an old card.
    func takeLaunchFrame() -> CGRect? {
        defer { launch = nil }
        guard let launch, Date.now.timeIntervalSince(launch.at) < 2, launch.frame.width > 0 else { return nil }
        return launch.frame
    }

    /// A title asked to play while this film is reduced: the viewer says whether it takes its place.
    struct Replacement: Identifiable {
        let id = UUID()
        let playing: String
        let next: String
        fileprivate let answer: CheckedContinuation<Bool, Never>
    }

    private(set) var replacement: Replacement?

    /// True at once when no reduced film is at stake; the same film asked again opens its player instead.
    func confirmReplacing(with item: MediaItem) async -> Bool {
        guard isMinimized, let playing = controller?.session?.item else { return true }
        if playing.id == item.id, playing.type == .movie {
            isMinimized = false
            return false
        }
        answerReplacement(false)
        return await withCheckedContinuation { replacement = Replacement(playing: playing.name, next: item.name, answer: $0) }
    }

    func answerReplacement(_ replaces: Bool) {
        replacement?.answer.resume(returning: replaces)
        replacement = nil
    }

    func load(_ session: PlaybackSession, playback: PlaybackCoordinator) {
        guard session.id != loadedSessionID else { return }
        let controller = controller ?? PlayerController(playback: playback)
        self.controller = controller
        if nowPlaying == nil { nowPlaying = NowPlaying(controller: controller) }
        if pictureInPicture == nil { pictureInPicture = PictureInPicture(engine: controller.engine) }
        loadedSessionID = session.id
        controller.load(session)
        prefetchIndexOncePlaying(controller)
    }

    /// The film's index, read ahead once the film plays: a TV picked later starts sooner (`MatroskaIndexLoader`).
    private func prefetchIndexOncePlaying(_ controller: PlayerController) {
        indexTask?.cancel()
        indexTask = Task { [weak controller] in
            for _ in 0..<600 {
                guard let engine = controller?.engine, !Task.isCancelled else { return }
                if engine.phase == .playing, engine.duration > 0, let url = engine.currentURL {
                    return MatroskaIndexLoader.prefetch(url)
                }
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }

    @ObservationIgnored private var indexTask: Task<Void, Never>?

    /// The film closed, from the player or by itself while reduced: nothing of it stays behind.
    func end() {
        guard let controller else { return }
        nowPlaying?.end()
        nowPlaying = nil
        pictureInPicture?.end()
        pictureInPicture = nil
        ExternalDisplay.shared.video = nil
        indexTask?.cancel()
        // Before `close()`, which comes back here through `PlaybackCoordinator.onClose`.
        self.controller = nil
        answerReplacement(false)
        loadedSessionID = nil
        isMinimized = false
        controller.close()
    }
}
