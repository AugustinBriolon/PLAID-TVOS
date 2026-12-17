import SwiftUI

/// Full-screen player: libVLC video surface with a 10-foot transport overlay.
/// Remote: click = play/pause (or confirm a scrub), left/right = scrub preview (accelerates),
/// circle on the clickpad ring = fast scrub, down = the controls (Recommencer, Audio, Sous-titres, Épisode suivant),
/// Menu = cancel scrub, keep the restart, watch the credits, hide controls, close.
/// After any of these buttons acts, the focus leaves it: a second click meant as « pause » repeated the action.
struct PlayerView: View {
    let session: PlaybackSession
    @State private var controller: PlayerController
    @State private var thumbnails = ThumbnailProvider()
    @State private var scrubber = Scrubber()
    @State private var ring: RemoteRingInput?
    @State private var controlsVisible = true
    @State private var lastInteraction = Date()
    @State private var panel: TrackColumn?
    @FocusState private var focus: PlayerFocus?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    @Environment(AuthService.self) private var auth

    private static let controlsBandHeight: CGFloat = 170
    /// Strict: while the track panel or a button has focus the player must not react to remote touches.
    private var surfaceFocused: Bool { focus == .surface }
    private var isOverlayVisible: Bool { controlsVisible || scrubber.isActive }
    init(session: PlaybackSession, playback: PlaybackCoordinator) {
        self.session = session
        _controller = State(initialValue: PlayerController(playback: playback))
    }

    private var engine: VLCPlayerEngine { controller.engine }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VideoSurface(view: engine.videoView).ignoresSafeArea()
                // Only the subtitle lines move above the controls: the picture keeps its size and place.
                // Whatever the track: a file added later (an extension's) is not always reported as selected.
                .onChange(of: isOverlayVisible, initial: true) { _, lifts in
                    engine.liftSubtitles(by: lifts ? Self.controlsBandHeight : 0)
                }

            Button(action: surfaceClick) {
                Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
            }
            .buttonStyle(SurfaceButtonStyle())
            .focused($focus, equals: .surface)
            .accessibilityLabel(surfaceLabel)
            .onMoveCommand(perform: handleMove)
            // Without this the full-screen surface also sits "below" the buttons and steals their focus.
            .padding(.bottom, isOverlayVisible ? Self.controlsBandHeight : 0)
            // While the track panel is open the focus stays inside it: left beside the panel, the surface took the
            // focus on a move from the audio column to the subtitles one (focus audit, ADR 0032). Menu closes the panel.
            .disabled(panel != nil)
            .transaction { $0.animation = nil }
            .ignoresSafeArea()

            if controller.isAdvancing {
                StateView(kind: .loading("Chargement de l’épisode suivant…"))
            } else if controller.isStalled {
                StateView(kind: .loading("La connexion est lente…"))
            } else if engine.phase == .opening {
                StateView(kind: .loading(controller.candidateIndex == 0
                    ? "Chargement de la vidéo…"
                    : "Source illisible, essai de la source \(controller.candidateIndex + 1)…"))
            }

            // Top HUD: title & metadata sliding smoothly to/from top edge
            ZStack(alignment: .topLeading) {
                if isOverlayVisible {
                    topOverlay
                        .transition(topTransition)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .allowsHitTesting(isOverlayVisible)

            // Bottom HUD: scrub bar, timestamp & transport buttons sliding to/from bottom edge
            ZStack(alignment: .bottomLeading) {
                if isOverlayVisible {
                    bottomOverlay
                        .transition(bottomTransition)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .allowsHitTesting(isOverlayVisible)

            // Over the opening, controls or not. Not focusable: a click on the picture skips it (ADR 0054).
            if controller.showsSkipOpening, panel == nil, !scrubber.isActive {
                PlayerPill.skipOpening.focusLook(focus == .surface)
                    .padding(.trailing, Theme.Spacing.gutter)
                    .padding(.bottom, isOverlayVisible ? Self.controlsBandHeight + Theme.Spacing.m : Theme.Spacing.xl)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .allowsHitTesting(false)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .trailing)))
            }

            // Over the credits: two buttons that take the focus when they appear (ADR 0064).
            if let progress = controller.upNextProgress, panel == nil, !scrubber.isActive {
                creditsChoices(progress: progress)
                    .padding(.trailing, Theme.Spacing.gutter)
                    .padding(.bottom, isOverlayVisible ? Self.controlsBandHeight + Theme.Spacing.m : Theme.Spacing.xl)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .trailing)))
            }

            // After « Recommencer »: focused, so a second click by mistake only undoes the first (ADR 0074).
            if let position = controller.restartUndoPosition, panel == nil, !scrubber.isActive {
                Button("Revenir à \(Self.format(position))", systemImage: "arrow.uturn.forward", action: undoRestart)
                    .buttonStyle(CreditsChoiceStyle())
                    .focused($focus, equals: .undoRestart)
                    .focusSection()
                    .padding(.trailing, Theme.Spacing.gutter)
                    .padding(.bottom, isOverlayVisible ? Self.controlsBandHeight + Theme.Spacing.m : Theme.Spacing.xl)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .trailing)))
            }

            if panel != nil {
                TrackPanelView(engine: engine, focus: $focus, selectAudio: controller.chooseAudio, selectSubtitle: controller.chooseSubtitle,
                               moveSubtitleDelay: controller.moveSubtitleDelay) { interact() }
                    .padding(.leading, Theme.Spacing.gutter)
                    .padding(.bottom, Self.controlsBandHeight + Theme.Spacing.m)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.97, anchor: .bottomLeading)))
            }
        }
        .animation(Theme.Motion.panel, value: panel)
        .animation(overlayAnimation, value: isOverlayVisible)
        .animation(Theme.Motion.fade, value: controller.showsNextEpisode)
        .animation(Theme.Motion.fade, value: controller.showsSkipOpening)
        .animation(Theme.Motion.fade, value: controller.restartUndoPosition == nil)
        .onAppear {
            controller.load(session)
            focus = .surface
            ring = RemoteRingInput { radians in jog(radians) }
            #if DEBUG
            // Store-screenshot automation: `-plaidDebugPanel subtitles` opens the track panel once tracks are known.
            // `-plaidDebugAddSubtitle <url>`: adds a subtitle file the way an extension's would be.
            if let link = UserDefaults.standard.string(forKey: "plaidDebugAddSubtitle"), let url = URL(string: link) {
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(3))
                    engine.addSubtitle(url)
                }
            }
            if UserDefaults.standard.string(forKey: "plaidDebugPanel") == "subtitles" {
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(4))
                    if let track = engine.subtitleTracks.first(where: { $0.id >= 0 }) { controller.chooseSubtitle(track.id) }
                    controller.moveSubtitleDelay(by: 2)
                    openPanel(.subtitles)
                }
            }
            #endif
        }
        .onDisappear {
            // Must stop libVLC here: dismissing the cover (or covering it with Welcome) otherwise
            // leaves the media player alive, so a later play stacks a second audio stream.
            ring?.stop()
            DisplayMatch.reset(engine.videoView.window)
            controller.close()
            RemoteTiltModel.shared.start()
        }
        // Only tear down when a signed-in session is revoked mid-playback — guests are never authenticated.
        .onChange(of: auth.isAuthenticated) { wasSignedIn, isSignedIn in
            if wasSignedIn && !isSignedIn { controller.close() }
        }
        .onChange(of: session.id) {
            _ = scrubber.cancel()
            controller.load(session)
        }
        .onChange(of: controller.showsNextEpisode) { _, shown in
            if shown {
                // From the picture (or the fixed button it replaces) only: a viewer busy in the controls keeps their place.
                if focus == .surface || focus == nil || focus == .nextEpisodeButton, panel == nil, !scrubber.isActive { moveFocus(to: .nextEpisodeCard) }
            } else if isOnCreditsChoice {
                focus = .surface
            }
        }
        .onChange(of: engine.currentURL) {
            thumbnails.reset(url: engine.currentURL, options: engine.currentOptions,
                             headers: controller.currentStream?.behaviorHints?.proxyHeaders?.httpHeaders ?? [:])
        }
        // « Adapter au contenu »: the TV switches to the film's rate once libVLC reports it.
        .onChange(of: engine.videoFrameRate) { _, rate in
            if AppPreferences.shared.matchFrameRate { DisplayMatch.apply(frameRate: rate, to: engine.videoView.window) }
        }
        // Build the preview grid once playback is stable, so it never competes with startup buffering.
        .onChange(of: engine.playedSeconds >= 20) { _, stable in
            if stable { thumbnails.startPrefetch(duration: engine.duration, around: engine.currentTime) }
        }
        // Moving between track rows or buttons is an interaction: the idle delay starts again.
        .onChange(of: focus) { _, newFocus in
            if newFocus != nil, newFocus != .surface { lastInteraction = Date() }
            // Showing the controls from a click on the picture left the focus on nothing (measured): the next swipe
            // then went nowhere and read as a remote that ignored a press.
            if newFocus == nil, panel == nil, !controller.isAdvancing { moveFocus(to: .surface) }
        }
        .onChange(of: controller.restartUndoPosition == nil) { _, gone in
            if gone, focus == .undoRestart { focus = .surface }
        }
        .onPlayPauseCommand(perform: primaryAction)
        .onExitCommand(perform: handleExit)
        // Also when playback starts or resumes: a source slower to open than the delay left the controls up for good.
        .task(id: IdleTrigger(lastInteraction: lastInteraction, isPlaying: engine.phase == .playing)) {
            // A newer interaction cancels this task: it must not hide anything then.
            // A track list takes longer to read than the transport bar: it closed under the viewer after five seconds.
            do { try await Task.sleep(for: .seconds(panel == nil ? 5 : 15)) } catch { return }
            guard engine.phase == .playing, !scrubber.isActive else { return }
            // VoiceOver reads a button longer than the delay: the controls wait for the viewer.
            if voiceOverEnabled, !surfaceFocused { return }
            controlsVisible = false
            // These stand over the picture without the controls: they keep the focus.
            guard !isOnCreditsChoice, focus != .undoRestart else { return }
            panel = nil
            moveFocus(to: .surface)
        }
    }

    // MARK: Remote

    /// What a click on the surface does, for VoiceOver.
    private var surfaceLabel: String {
        if scrubber.isActive { return "Valider la position" }
        return engine.phase == .paused ? "Lecture" : "Pause"
    }

    /// A click on the picture skips the opening while its pill shows; Play/Pause still pauses.
    private func surfaceClick() {
        if panel == nil, !scrubber.isActive, controller.showsSkipOpening {
            controller.skipOpening()
            return
        }
        primaryAction()
    }

    private var isOnCreditsChoice: Bool { focus == .watchCredits || focus == .nextEpisodeCard }

    /// « Regarder le générique »: the card goes, the credits play on, the picture gets the focus back.
    private func watchCredits() {
        controller.dismissUpNext()
        moveFocus(to: .surface)
    }

    private func creditsChoices(progress: Double) -> some View {
        HStack(spacing: Theme.Spacing.m) {
            Button("Regarder le générique", systemImage: "list.and.film", action: watchCredits)
                .buttonStyle(CreditsChoiceStyle())
                .focused($focus, equals: .watchCredits)
            if let next = controller.nextEpisode {
                Button(UpNext.nextTitle(next), systemImage: "forward.end.fill", action: playNextEpisode)
                    .buttonStyle(CreditsChoiceStyle(progress: progress))
                    .focused($focus, equals: .nextEpisodeCard)
                    .accessibilityLabel(UpNext.nextAccessibilityLabel(next))
                    .accessibilityValue(controller.upNextCountdownValue)
            }
        }
        .focusSection()
    }

    private func playNextEpisode() {
        controller.playNextEpisode()
        moveFocus(to: .surface)
    }

    private func restart() {
        controller.restart()
        interact()
        moveFocus(to: controller.restartUndoPosition == nil ? .surface : .undoRestart)
    }

    private func undoRestart() {
        controller.undoRestart()
        moveFocus(to: .surface)
    }

    private func primaryAction() {
        if panel != nil {
            closePanel()
            return
        }
        if let target = scrubber.commit() {
            engine.seek(to: target)
            engine.play()
        } else {
            engine.togglePlayPause()
        }
        interact()
    }

    private func handleMove(_ direction: MoveCommandDirection) {
        if panel != nil {
            interact()
            return
        }
        switch direction {
        case .left, .right:
            // Circling the ring also emits arrow moves; the jog already handles that gesture.
            guard ring?.isRotating != true else { return }
            scrub { $0.step(forward: direction == .right, current: engine.currentTime, duration: engine.duration) }
        case .down:
            // A swipe down means "go to the buttons": abandon any seek preview that the same gesture started.
            if scrubber.isActive {
                _ = scrubber.cancel()
                engine.play()
            }
            // The surface covers the whole screen, so the focus engine never finds the buttons "below" it.
            // The buttons may not exist yet (controls hidden): show them first, focus after layout.
            controlsVisible = true
            lastInteraction = Date()
            // Controls already up: the focus engine moves down by itself, into `firstControl` (default focus). Hidden:
            // there is nothing below yet, so ask once they exist. A single yield was not enough: the focus stayed on
            // the picture and the next arrows scrubbed.
            moveFocus(to: firstControl)
        default:
            interact()
        }
    }

    private func jog(_ radians: Double) {
        guard surfaceFocused, engine.duration > 0, engine.phase == .playing || engine.phase == .paused else { return }
        scrub { $0.jog(radians: radians, current: engine.currentTime, duration: engine.duration) }
    }

    private func scrub(_ change: (inout Scrubber) -> Void) {
        guard engine.duration > 0 else { return }
        if !scrubber.isActive {
            engine.pause()
            thumbnails.startPrefetch(duration: engine.duration, around: engine.currentTime)
        }
        change(&scrubber)
        thumbnails.request(time: scrubber.position, duration: engine.duration)
        interact()
    }

    /// Menu peels one layer: cancel a seek, else dismiss « Épisode suivant », else hide visible controls, else close.
    private func handleExit() {
        if panel != nil {
            closePanel()
        } else if scrubber.isActive {
            _ = scrubber.cancel()
            engine.play()
            interact()
        } else if controller.restartUndoPosition != nil {
            controller.dismissRestartUndo()
            moveFocus(to: .surface)
        } else if controller.showsNextEpisode {
            watchCredits()
        } else if controlsVisible {
            controlsVisible = false
            focus = .surface
        } else {
            controller.close()
        }
    }

    private func openPanel(_ column: TrackColumn) {
        panel = column
        interact()
        let tracks = column == .audio ? engine.audioTracks : engine.subtitleTracks
        let selected = column == .audio ? engine.selectedAudioID : engine.selectedSubtitleID
        // Subtitles can be off (-1); audio falls back to its first track.
        let target = tracks.contains { $0.id == selected } || (column == .subtitles && selected < 0)
            ? selected : tracks.first { $0.id >= 0 }?.id ?? -1
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(80))
            focus = column == .audio ? .audioTrack(target) : .subtitleTrack(target)
        }
    }

    private func closePanel() {
        let back: PlayerFocus = panel == .subtitles ? .subtitleButton : .audioButton
        panel = nil
        moveFocus(to: back)
    }

    /// The controls are disabled while the panel is open: let them come back before giving one the focus.
    /// The focus engine sometimes refuses a request made while it is still settling (measured after a seek, and the
    /// 80 ms wait itself took up to 700 ms while libVLC buffered): ask again, or the arrows that follow scrub the
    /// picture instead of moving between the buttons.
    private func moveFocus(to target: PlayerFocus) {
        // Read now, not when the task runs: under load the task ran up to a second later, after the focus engine had
        // already moved (to « Recommencer »), and sent the focus elsewhere under the viewer's click.
        let start = focus
        Task { @MainActor in
            for delay in [80, 250, 600, 1200] {
                try? await Task.sleep(for: .milliseconds(delay))
                // Taken, or the viewer has moved on meanwhile: leave the focus where it is.
                if focus == target || (focus != start && focus != nil) { return }
                focus = target
            }
        }
    }

    private func interact() {
        controlsVisible = true
        lastInteraction = Date()
    }

    // MARK: Overlay

    private var displayedTime: Double { scrubber.isActive ? scrubber.position : engine.currentTime }

    // MARK: Overlay Components

    @ViewBuilder
    private var topOverlay: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
            Text(session.item.name)
                .font(Theme.Typography.rowTitle)
                .lineLimit(1)
            if let subtitle = session.subtitle {
                Text(subtitle)
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Theme.Spacing.gutter)
        .padding(.top, Theme.Spacing.xl)
        .padding(.bottom, Theme.Spacing.xxl)
        .background {
            LinearGradient(
                stops: [
                    .init(color: .black.opacity(0.85), location: 0.0),
                    .init(color: .black.opacity(0.40), location: 0.6),
                    .init(color: .clear, location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea(edges: [.top, .horizontal])
            .allowsHitTesting(false)
        }
    }

    @ViewBuilder
    private var bottomOverlay: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            ScrubBar(
                playedFraction: engine.duration > 0 ? engine.currentTime / engine.duration : 0,
                headFraction: engine.duration > 0 ? displayedTime / engine.duration : 0,
                isScrubbing: scrubber.isActive,
                preview: thumbnails.image,
                headLabel: Self.format(displayedTime)
            )
            HStack(spacing: Theme.Spacing.m) {
                Image(systemName: engine.phase == .paused && !scrubber.isActive ? "play.fill" : "pause.fill")
                    .font(.system(size: 26))
                    .contentTransition(.symbolEffect(.replace))
                Text("\(Self.format(displayedTime)) / \(Self.format(engine.duration))")
                    .font(Theme.Typography.meta)
                Spacer()
                Text("-" + Self.format(max(engine.duration - displayedTime, 0)))
                    .font(Theme.Typography.meta)
                    .foregroundStyle(Theme.Palette.textSecondary)
            }
            HStack(spacing: Theme.Spacing.m) {
                // « Recommencer » on the left and « Épisode suivant » on the right, as on the iPhone.
                Button("Recommencer", systemImage: "arrow.counterclockwise", action: restart)
                    .buttonStyle(PillButtonStyle())
                    .focused($focus, equals: .restartButton)
                    .disabled(panel != nil)
                // A button that opens nothing is not shown: disabled, it stayed on screen but could not take focus.
                if hasSelectableTracks(engine.audioTracks) {
                    Button("Audio", systemImage: "speaker.wave.2") { openPanel(.audio) }
                        .buttonStyle(PillButtonStyle())
                        .focused($focus, equals: .audioButton)
                        .disabled(panel != nil)
                }
                if hasSelectableTracks(engine.subtitleTracks) {
                    Button("Sous-titres", systemImage: "captions.bubble") { openPanel(.subtitles) }
                        .buttonStyle(PillButtonStyle())
                        .focused($focus, equals: .subtitleButton)
                        .disabled(panel != nil)
                }
                Spacer(minLength: 0)
                if showsNextEpisodeButton, let next = controller.nextEpisode {
                    Button(UpNext.nextTitle(next), systemImage: "forward.end.fill", action: playNextEpisode)
                        .buttonStyle(PillButtonStyle())
                        .focused($focus, equals: .nextEpisodeButton)
                        .accessibilityLabel(UpNext.nextAccessibilityLabel(next))
                        .disabled(panel != nil)
                }
            }
            .focusSection()
            // Down from the picture lands on `firstControl`, not on whichever button is nearest: that was « Recommencer »,
            // and a quick click restarted the episode. « Épisode suivant » is the safe one, so it takes the focus.
            .defaultFocus($focus, firstControl, priority: .userInitiated)
            // Dimmed, never invisible: at opacity 0 tvOS dropped the buttons from the focus engine and did not take them
            // back, so down after a scrub stayed on the picture (8 of 8 runs, PlayerButtonsTests).
            .opacity(scrubber.isActive ? 0.25 : 1)
            .animation(Theme.Motion.panel, value: scrubber.isActive)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Theme.Spacing.gutter)
        .padding(.top, Theme.Spacing.xxl)
        .padding(.bottom, Theme.Spacing.xl)
        .background {
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.0),
                    .init(color: .black.opacity(0.40), location: 0.4),
                    .init(color: .black.opacity(0.90), location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea(edges: [.bottom, .horizontal])
            .allowsHitTesting(false)
        }
    }

    private var topTransition: AnyTransition {
        if reduceMotion {
            return .opacity
        }
        return .move(edge: .top).combined(with: .opacity)
    }

    private var bottomTransition: AnyTransition {
        if reduceMotion {
            return .opacity
        }
        return .move(edge: .bottom).combined(with: .opacity)
    }

    private var overlayAnimation: Animation {
        if reduceMotion {
            return Theme.Motion.fade
        }
        return isOverlayVisible ? Theme.Motion.overlayEntrance : Theme.Motion.overlayExit
    }

    /// The button down from the picture goes to: « Épisode suivant » on a series, whatever its place in the row.
    private var firstControl: PlayerFocus {
        showsNextEpisodeButton ? .nextEpisodeButton
            : hasSelectableTracks(engine.audioTracks) ? .audioButton
            : hasSelectableTracks(engine.subtitleTracks) ? .subtitleButton : .restartButton
    }

    /// Not twice on screen: over the credits the card already offers it.
    private var showsNextEpisodeButton: Bool { controller.nextEpisode != nil && !controller.showsNextEpisode }

    private func hasSelectableTracks(_ tracks: [MediaTrack]) -> Bool {
        tracks.contains { $0.id >= 0 }
    }

    static func format(_ seconds: Double) -> String {
        let total = Int(max(seconds, 0))
        let (hours, minutes, secs) = (total / 3600, total % 3600 / 60, total % 60)
        return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, secs) : String(format: "%d:%02d", minutes, secs)
    }
}

/// What starts the idle delay of the controls again.
private struct IdleTrigger: Equatable {
    let lastInteraction: Date
    let isPlaying: Bool
}

/// Progress track with a scrub head; while scrubbing, a frame preview and timestamp float above the head.
private struct ScrubBar: View {
    let playedFraction: Double
    let headFraction: Double
    let isScrubbing: Bool
    let preview: CGImage?
    let headLabel: String

    private static let previewSize = CGSize(width: 384, height: 216)

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let headX = width * min(max(headFraction, 0), 1)
            ZStack(alignment: .bottomLeading) {
                Capsule().fill(Theme.Palette.track).frame(height: 6)
                Capsule().fill(Theme.Palette.accent)
                    .frame(width: width * min(max(playedFraction, 0), 1), height: 6)
                Circle().fill(Theme.Palette.accent)
                    .frame(width: 16, height: 16)
                    .scaleEffect(isScrubbing ? 1.625 : 1.0)
                    .offset(x: headX - 8, y: 5)
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
            .overlay(alignment: .bottomLeading) {
                if isScrubbing {
                    previewCard
                        .offset(
                            x: min(max(headX - Self.previewSize.width / 2, 0), width - Self.previewSize.width),
                            y: -40
                        )
                        .transition(.opacity.combined(with: .scale(scale: 0.95)))
                }
            }
        }
        .frame(height: 26)
        .animation(Theme.Motion.focus, value: isScrubbing)
    }

    private var previewCard: some View {
        VStack(spacing: Theme.Spacing.xs) {
            ZStack {
                Color.black
                if let preview {
                    Image(decorative: preview, scale: 1).resizable().scaledToFill()
                } else {
                    ProgressView()
                }
            }
            .frame(width: Self.previewSize.width, height: Self.previewSize.height)
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).strokeBorder(.white, lineWidth: 3) }
            Text(headLabel)
                .font(Theme.Typography.rowTitle.monospacedDigit())
                .shadow(color: .black, radius: 6)
        }
    }
}

/// The invisible full-screen button that receives remote clicks; it draws nothing on focus.
private struct SurfaceButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label }
}

private struct VideoSurface: UIViewRepresentable {
    let view: UIView
    func makeUIView(context: Context) -> UIView { view }
    func updateUIView(_ uiView: UIView, context: Context) {}
}
