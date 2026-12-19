import Foundation
import Observation
import SwiftUI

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

    /// The card just tapped to play, for the player to grow out of (`takeLaunch`).
    @ObservationIgnored private var launch: (card: PlayerLaunch, at: Date)?
    /// A page to open under the player once it covers the screen (`openUnderPlayer`).
    @ObservationIgnored private var underPlayer: (open: () -> Void, at: Date)?

    /// The bar waits while the player grows out of a card: put in the tab bar then, it laid the pages out again under
    /// the moving player, which lost frames. It comes once the player covers the screen.
    private(set) var holdsBar = false

    func noteLaunch(_ card: PlayerLaunch) {
        launch = (card, .now)
        holdsBar = true
        // A tap that never opens the player (the same film asked again, a search already running) must not keep it.
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            if self?.launch == nil || self?.isMoving == false { self?.holdsBar = false }
        }
    }

    /// The tapped card's picture, shown where the film's picture will be until the film plays: the card grows into
    /// the player and its picture becomes the film's, with no black screen in between.
    var poster: URL?

    /// The tapped card, once. Good for two seconds only: a play that never opened (no source, a replacement refused)
    /// must not make a later opening from the bar grow out of an old card.
    func takeLaunch() -> PlayerLaunch? {
        defer { launch = nil }
        guard let launch, Date.now.timeIntervalSince(launch.at) < 2, launch.card.frame.width > 0 else { return nil }
        return launch.card
    }

    /// Opens `page` under the player, without animation, once the player covers the screen; or as it leaves, when it
    /// closes before (no source). Pushed at the tap, the page's own transition and loading ran under the growing
    /// player and held it back by a second and a half (screen recordings, 2026-12-19).
    func openUnderPlayer(_ page: @escaping () -> Void) { underPlayer = (page, .now) }

    var opensPageUnderPlayer: Bool { underPlayer != nil }

    /// The player covers the screen or leaves it: the page waiting for it opens.
    func playerCovered() {
        holdsBar = false
        guard let underPlayer else { return }
        self.underPlayer = nil
        guard Date.now.timeIntervalSince(underPlayer.at) < 10 else { return }
        var transaction = Transaction()
        transaction.disablesAnimations = true
        #if DEBUG
        MotionProbe.mark("page under") { withTransaction(transaction, underPlayer.open) }
        #else
        withTransaction(transaction, underPlayer.open)
        #endif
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
        #if DEBUG
        MotionProbe.mark("load") { controller.load(session) }
        #else
        controller.load(session)
        #endif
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

    /// The player is opening: a film's start waits for it to stand still (`untilStill`).
    @ObservationIgnored var isMoving = false {
        didSet {
            guard !isMoving else { return }
            let waiting = stillWaiters
            stillWaiters = []
            waiting.forEach { $0.resume() }
        }
    }

    @ObservationIgnored private var stillWaiters: [CheckedContinuation<Void, Never>] = []

    func untilStill() async {
        guard isMoving else { return }
        // Should an animation never report its end. Not sooner: just after launch an opening took more than a
        // second, and the film started mid-way froze the half-open player for 3.6 s (2026-12-19).
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            self?.isMoving = false
        }
        await withCheckedContinuation { stillWaiters.append($0) }
    }

    /// Closed with the player's X, until the player has slid off the screen (`leave`).
    private(set) var isLeaving = false

    /// Closed from the player: the film pauses at once and the player slides off; libVLC stops once it is gone
    /// (`finishLeaving`). Its stop holds the main thread, and the slide's first frames froze (54 ms measured,
    /// `scripts/perf/motion.py`, 2026-12-19).
    func leave() {
        guard let controller, !isLeaving else { return }
        #if DEBUG
        MotionProbe.mark("pause") { if !controller.engine.isCasting { controller.engine.pause() } }
        #else
        if !controller.engine.isCasting { controller.engine.pause() }
        #endif
        isLeaving = true
    }

    func finishLeaving() {
        guard isLeaving else { return }
        isLeaving = false
        #if DEBUG
        MotionProbe.mark("close") { controller?.close() }
        #else
        controller?.close()
        #endif
    }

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
