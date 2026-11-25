import SwiftUI

/// Full-screen player: libVLC video surface with a 10-foot transport overlay.
/// Remote: click = play/pause (or confirm a scrub), left/right = scrub preview (accelerates),
/// circle on the clickpad ring = fast scrub, down = Audio / Sous-titres, Menu = cancel scrub, hide controls, close.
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
    @Environment(AuthService.self) private var auth

    private static let controlsBandHeight: CGFloat = 170
    /// Strict: while the track panel or a button has focus the player must neither hide the controls
    /// nor react to remote touches.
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

            // Over the opening or the credits, controls or not. Not focusable: a click on the picture acts on it, Menu
            // dismisses the next-episode one, so the surface keeps the focus it already manages (ADR 0054).
            if let pill = playerPill, panel == nil, !scrubber.isActive {
                pill
                    .padding(.trailing, Theme.Spacing.gutter)
                    .padding(.bottom, isOverlayVisible ? Self.controlsBandHeight + Theme.Spacing.m : Theme.Spacing.xl)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .allowsHitTesting(false)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .trailing)))
            }

            if panel != nil {
                TrackPanelView(engine: engine, focus: $focus, selectAudio: controller.chooseAudio, selectSubtitle: controller.chooseSubtitle) { interact() }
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
        .onAppear {
            controller.load(session)
            focus = .surface
            ring = RemoteRingInput { radians in jog(radians) }
        }
        .onDisappear {
            // Must stop libVLC here: dismissing the cover (or covering it with Welcome) otherwise
            // leaves the media player alive, so a later play stacks a second audio stream.
            ring?.stop()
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
        .onChange(of: engine.currentURL) { thumbnails.reset(url: engine.currentURL) }
        // Build the preview grid once playback is stable, so it never competes with startup buffering.
        .onChange(of: engine.playedSeconds >= 20) { _, stable in
            if stable { thumbnails.startPrefetch(duration: engine.duration, around: engine.currentTime) }
        }
        // Moving between track rows is an interaction: keep the options visible while browsing.
        .onChange(of: focus) { _, newFocus in
            if panel != nil, newFocus != .surface { lastInteraction = Date() }
        }
        .onPlayPauseCommand(perform: primaryAction)
        .onExitCommand(perform: handleExit)
        .task(id: lastInteraction) {
            // A newer interaction cancels this task: it must not hide anything then.
            // A track list takes longer to read than the transport bar: it closed under the viewer after five seconds.
            do { try await Task.sleep(for: .seconds(panel == nil ? 5 : 15)) } catch { return }
            guard engine.phase == .playing, !scrubber.isActive else { return }
            // Options and transport share the same idle timeout; a click beside the panel also peels it.
            if panel != nil || surfaceFocused {
                panel = nil
                controlsVisible = false
                moveFocus(to: .surface)
            }
        }
    }

    // MARK: Remote

    /// What a click on the surface does, for VoiceOver.
    private var surfaceLabel: String {
        if scrubber.isActive { return "Valider la position" }
        return engine.phase == .paused ? "Lecture" : "Pause"
    }

    /// A click on the picture skips the opening or starts the next episode while its pill shows; Play/Pause still pauses.
    private func surfaceClick() {
        if panel == nil, !scrubber.isActive, controller.showsSkipOpening {
            controller.skipOpening()
            return
        }
        if panel == nil, !scrubber.isActive, controller.showsNextEpisode {
            controller.playNextEpisode()
            return
        }
        primaryAction()
    }

    private var playerPill: PlayerPill? {
        if controller.showsSkipOpening { return .skipOpening }
        return controller.upNextProgress.map { .upNext(progress: $0) }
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
            // A hidden button cannot take focus: go to the first one that exists, or stay on the picture.
            let target: PlayerFocus? = hasSelectableTracks(engine.audioTracks) ? .audioButton
                : hasSelectableTracks(engine.subtitleTracks) ? .subtitleButton : nil
            guard let target else { break }
            Task { @MainActor in
                await Task.yield()
                focus = target
            }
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
        } else if controller.showsNextEpisode {
            controller.dismissUpNext()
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
    private func moveFocus(to target: PlayerFocus) {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(80))
            focus = target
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
            }
            .focusSection()
            .opacity(scrubber.isActive ? 0 : 1)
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

    private func hasSelectableTracks(_ tracks: [MediaTrack]) -> Bool {
        tracks.contains { $0.id >= 0 }
    }

    static func format(_ seconds: Double) -> String {
        let total = Int(max(seconds, 0))
        let (hours, minutes, secs) = (total / 3600, total % 3600 / 60, total % 60)
        return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, secs) : String(format: "%d:%02d", minutes, secs)
    }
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
