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
    var isMinimized = false {
        didSet {
            pictureInPicture?.startsByItself = !isMinimized
            nowPlaying?.isReduced = isMinimized
        }
    }

    func load(_ session: PlaybackSession, playback: PlaybackCoordinator) {
        guard session.id != loadedSessionID else { return }
        let controller = controller ?? PlayerController(playback: playback)
        self.controller = controller
        if nowPlaying == nil { nowPlaying = NowPlaying(controller: controller) }
        if pictureInPicture == nil { pictureInPicture = PictureInPicture(engine: controller.engine) }
        loadedSessionID = session.id
        controller.load(session)
    }

    /// The film closed, from the player or by itself while reduced: nothing of it stays behind.
    func end() {
        guard let controller else { return }
        nowPlaying?.end()
        nowPlaying = nil
        pictureInPicture?.end()
        pictureInPicture = nil
        ExternalDisplay.shared.video = nil
        // Before `close()`, which comes back here through `PlaybackCoordinator.onClose`.
        self.controller = nil
        loadedSessionID = nil
        isMinimized = false
        controller.close()
    }
}
