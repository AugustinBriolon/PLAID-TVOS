import AVKit
import SwiftUI
import TipKit

/// Touch player over the Apple TV app's `PlayerController` (candidate fallback, resume, default tracks, next episode).
/// Controls follow the same UX as the TV player: tap empty space to hide, auto-hide after idle playback.
struct MobilePlayerView: View {
    @Environment(PlaybackCoordinator.self) private var playback
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    /// Holds the film: reduced during a cast, this screen closes and the film plays on.
    let host: MobilePlayerHost
    /// Below 1 while the player grows out of a card: the close button and the spinner of the search for a source come
    /// in with it. The film's own buttons come later, the film being loaded once the player is still.
    var chromeOpacity: CGFloat = 1
    /// The film plays: its picture fades in over the card's.
    @State private var revealsPicture = false
    private var controller: PlayerController? { host.controller }
    private var pictureInPicture: PictureInPicture? { host.pictureInPicture }
    @State private var externalDisplay = ExternalDisplay.shared
    @State private var showsCast = false
    @State private var showsTracks = false
    /// The system AirPlay menu is open: the controls must stay, or its button leaves and the menu closes with it.
    @State private var airPlayOpen = false
    @State private var controlsVisible = true
    /// iPhone Duo partially folded: the controls have their own half and stay on screen.
    @State private var isFolded = false
    @State private var lastInteraction = Date()
    /// Position under the finger while the slider is dragged; the engine seeks once on release.
    @State private var scrubPosition: Double?
    @State private var scrubCommitTask: Task<Void, Never>?
    /// The side that just skipped (−10 or 10), shown briefly; `skipCount` drives the haptic tick.
    @State private var skipFlash: Double?
    @State private var skipCount = 0
    /// An AirPlay screen that cannot (or may not) show the source playing: asked before the picture goes to it.
    @State private var airPlayQuestion: AirPlayQuestion?
    @ScaledMetric(relativeTo: .largeTitle) private var playGlyph: CGFloat = 44

    private static let autoHideDelay: Duration = .seconds(5)
    private static let scrubSettleDelay: Duration = .milliseconds(400)

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            poster
            if let controller {
                // iPhone Duo partially folded: the picture on one side of the fold, the controls on the other.
                // The overlay arrangement draws its primary view on top when unfolded: the controls go first.
                FoldAwareOverlay {
                    chrome(controller)
                } secondary: {
                    picture(controller)
                }
                .onFoldChange { folded in
                    isFolded = folded
                    if folded { interact() }
                }
            } else {
                // The source is still being searched: the player is already there, closing it cancels the search.
                ProgressView().controlSize(.large).tint(.white)
                    .opacity(chromeOpacity)
                    .transition(.opacity)
                VStack {
                    HStack(spacing: Theme.Spacing.s) {
                        Button {
                            playback.close()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.body.weight(.semibold))
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Fermer")
                        Text(playback.resolvingItem?.name ?? "").font(.headline)
                        Spacer(minLength: 0)
                    }
                    Spacer(minLength: 0)
                }
                .padding()
                .foregroundStyle(.white)
                .opacity(chromeOpacity)
            }
        }
        .onChange(of: controller?.engine.phase) { _, phase in
            guard host.poster != nil, let phase, phase != .idle, phase != .opening else { return }
            withAnimation(.easeOut(duration: 0.25)) { revealsPicture = true } completion: {
                host.poster = nil
                revealsPicture = false
            }
        }
        .animation(.easeOut(duration: 0.2), value: controller?.engine.phase == .opening)
        .animation(Theme.Motion.fade, value: controller?.showsNextEpisode)
        .animation(Theme.Motion.fade, value: controller?.showsSkipOpening)
        .animation(Theme.Motion.fade, value: controller?.restartUndoPosition == nil)
        .animation(.easeOut(duration: 0.2), value: controller == nil)
        .persistentSystemOverlays(.hidden)
        .statusBarHidden(controlsVisible == false)
        .sheet(isPresented: $showsCast, onDismiss: interact) {
            if let controller { MobileCastSheet(controller: controller) }
        }
        .sheet(isPresented: $showsTracks, onDismiss: interact) {
            if let controller {
                MobileTrackSheet(audio: controller.engine.audioTracks, subtitles: controller.engine.subtitleTracks,
                                 selectedAudio: controller.engine.selectedAudioID,
                                 selectedSubtitle: controller.engine.selectedSubtitleID,
                                 chooseAudio: controller.chooseAudio, chooseSubtitle: controller.chooseSubtitle,
                                 subtitleDelay: controller.engine.subtitleDelay,
                                 moveSubtitleDelay: controller.moveSubtitleDelay,
                                 subtitlesNotice: controller.engine.castLacksSubtitles ? CastCompatibility.subtitlesNotCastNotice : controller.engine.castSubtitlesNotice)
            }
        }
        .sheet(item: $airPlayQuestion) { question in
            CastRefusalSheet(name: question.name, limits: question.limits, format: question.format,
                             alternative: question.alternative, certain: question.certain, onSwitch: { alternative in
                controller?.switchSource(to: alternative, for: question.name)
                controller?.engine.airPlayVideoTarget = question.name
            }, onTry: {
                controller?.engine.airPlayVideoTarget = question.name
            })
        }
        // The host loads each session (`MobileRootView`); this screen, opened again after a reduction, only shows it.
        .task(id: host.loadedSessionID) {
            guard let controller else { return }
            externalDisplay.video = controller.engine.videoView
            externalDisplay.refreshSoundRoute()
            sendPicture(to: externalDisplay.soundName)
            interact()
            #if DEBUG
            // `PLAID_DEBUG_MINI_PLAYER=Plaid Sim`: casts to that Chromecast once it is found, then reduces the player.
            // `PLAID_DEBUG_AIRPLAY_AFTER=5`: the film goes to AirPlay video that many seconds after it plays, as a TV
            // picked in the AirPlay menu; prints how long until the TV's player plays it (scripts/perf).
            if let delay = ProcessInfo.processInfo.environment["PLAID_DEBUG_AIRPLAY_AFTER"].flatMap(Double.init), !Self.debugReduced {
                Self.debugReduced = true
                await timeAirPlay(controller, after: delay)
            }
            if let name = ProcessInfo.processInfo.environment["PLAID_DEBUG_MINI_PLAYER"], !Self.debugReduced {
                Self.debugReduced = true
                await castThenMinimize(controller, to: name)
            }
            #endif
        }
        .task(id: lastInteraction) {
            do { try await Task.sleep(for: Self.autoHideDelay) } catch { return }
            guard let engine = controller?.engine else { return }
            if engine.phase == .playing, scrubPosition == nil, !showsCast, !showsTracks, !airPlayOpen, !isFolded {
                withAnimation(.easeOut(duration: 0.2)) { controlsVisible = false }
            }
        }
        .onChange(of: airPlayOpen) { _, open in if !open { interact() } }
        .onChange(of: externalDisplay.soundName) { _, name in sendPicture(to: name) }
        // No sleep in front of a film watched here. A Chromecast reads the film from this iPhone: a phone locked
        // by hand keeps serving it through `CastKeepAlive`.
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
        }
    }

    #if DEBUG
    private static var debugReduced = false

    private func timeAirPlay(_ controller: PlayerController, after delay: Double) async {
        let engine = controller.engine
        for _ in 0..<600 where engine.phase != .playing { try? await Task.sleep(for: .milliseconds(100)) }
        try? await Task.sleep(for: .seconds(delay))
        let start = ContinuousClock.now
        engine.airPlayVideoTarget = "Perf TV"
        for _ in 0..<3000 where !(engine.isOnAirPlayVideo && engine.phase == .playing) {
            try? await Task.sleep(for: .milliseconds(5))
        }
        let elapsed = ContinuousClock.now - start
        let ms = Double(elapsed.components.seconds) * 1000 + Double(elapsed.components.attoseconds) / 1e15
        print("PLAIDPERF|airplay video start|\(String(format: "%.1f", ms))")
    }

    /// `local`: no cast; the player opens again 12 s after it was reduced.
    private func castThenMinimize(_ controller: PlayerController, to name: String) async {
        let finder = ChromecastFinder.shared
        if name != "local" { finder.start() }
        for _ in 0..<60 where name != "local" {
            try? await Task.sleep(for: .seconds(1))
            if controller.engine.duration > 0, let device = finder.devices.first(where: { $0.name.hasPrefix(name) }),
               finder.service(for: device) != nil {
                controller.engine.cast(to: device)
                break
            }
        }
        for _ in 0..<60 where controller.engine.phase != .playing || (name != "local" && !controller.engine.playsElsewhere) {
            try? await Task.sleep(for: .seconds(1))
        }
        if name == "local" {
            try? await Task.sleep(for: .seconds(4))
            Task { [host] in
                try? await Task.sleep(for: .seconds(12))
                host.isMinimized = false
            }
        }
        host.isMinimized = true
    }
    #endif

    /// The sound went to an AirPlay screen: the picture follows (« Vidéo en AirPlay »), unless that screen cannot, or
    /// may not, show this source while another source of the film surely plays there; then the viewer picks.
    private func sendPicture(to name: String?) {
        guard let controller else { return }
        airPlayQuestion = nil
        guard AppPreferences.shared.airPlayVideo, let name, let route = ExternalDisplay.airPlayRoute() else {
            controller.engine.airPlayVideoTarget = nil
            return
        }
        let profile = CastDeviceMemory.shared.profile(id: VLCPlayerEngine.airPlayDeviceID(route.id), model: nil, fallback: .airPlay)
        let media = controller.engine.castMedia ?? controller.currentStream.map { CastMedia(release: $0.release) }
        let verdict = media.map(profile.verdict) ?? .plays
        guard let media, verdict != .plays else {
            controller.engine.airPlayVideoTarget = name
            return
        }
        Task {
            let alternative = await controller.compatibleSource(for: profile)
            // The route changed while the sources were ranked: that change asks its own question.
            guard externalDisplay.soundName == name else { return }
            guard CastDeviceProfile.asks(verdict, hasAlternative: alternative != nil) else {
                controller.engine.airPlayVideoTarget = name
                return
            }
            airPlayQuestion = AirPlayQuestion(name: name, limits: profile.limits, format: media.label,
                                              alternative: alternative, certain: verdict == .cannot)
        }
    }

    /// The tapped card's picture, 16:9 where the film's picture comes, until the film plays (`MobilePlayerHost.poster`).
    /// Under the film's picture, which fades in over it: one view from the search for a source to the first image, a
    /// second one drawn when the player arrived left a black frame in between (screen recording, 2026-12-19).
    @ViewBuilder private var poster: some View {
        if let url = host.poster {
            Color.clear
                .overlay {
                    Color.clear.aspectRatio(16 / 9, contentMode: .fit)
                        // The card's own size, so it comes from the memory cache at the first frame.
                        .overlay { RemoteImage(url: url, maxPixel: 800, showsPlaceholder: false) }
                        .clipped()
                }
                .ignoresSafeArea()
                .allowsHitTesting(false)
        }
    }

    /// The video and what sits on it: cast labels, the tap and double-tap zones, the loading spinner.
    private func picture(_ controller: PlayerController) -> some View {
        ZStack {
            // VLC's UIView eats touches: never attach gestures to the video surface itself.
            MobileVideoSurface(video: controller.engine.videoView, isOnTV: externalDisplay.isActive)
                .ignoresSafeArea()
                .allowsHitTesting(false)
                // Over the card's picture, which stays under it until the film plays. Never fully transparent:
                // libVLC does not start a film whose view is hidden (the film stayed on its spinner, 2026-12-19).
                .opacity(host.poster == nil || revealsPicture ? 1 : 0.01)
            let airPlayScreen = controller.engine.isOnAirPlayVideo ? externalDisplay.soundName : nil
            if let notice = controller.engine.castNotice, !controller.engine.isCasting {
                Label(notice, systemImage: "exclamationmark.tv")
                    .font(.callout)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Theme.Palette.textPrimary)
                    .padding(Theme.Spacing.m)
                    .background(.black.opacity(0.6), in: .rect(cornerRadius: Theme.Radius.card))
                    .padding(.top, 120)
                    .padding(.horizontal, Theme.Spacing.l)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .allowsHitTesting(false)
            } else if let castName = controller.engine.castName ?? externalDisplay.screenName ?? airPlayScreen {
                VStack(spacing: Theme.Spacing.xs) {
                    Label("Lecture sur \(castName)", systemImage: "tv")
                        .font(.title3.weight(.semibold))
                    if controller.engine.isCasting {
                        Text("Parcourez l'app ou quittez-la : l'iPhone envoie le film à la TV. Ne forcez pas sa fermeture.")
                            .font(.caption)
                    }
                }
                .foregroundStyle(Theme.Palette.textSecondary)
                .allowsHitTesting(false)
            } else if let soundName = externalDisplay.soundName, !externalDisplay.isMirrored {
                // AirPlay from a libVLC player carries the sound only: say where the picture comes from.
                VStack(spacing: Theme.Spacing.xs) {
                    Label("Son sur \(soundName)", systemImage: "airplayaudio")
                        .font(.headline)
                    Text("Image : Centre de contrôle → Recopie de l'écran")
                        .font(.caption)
                }
                .foregroundStyle(Theme.Palette.textSecondary)
                .padding(.top, 120)
                .frame(maxHeight: .infinity, alignment: .top)
                .allowsHitTesting(false)
            }

            // Always above the video so a tap can show controls again after they hide. The outer thirds also take
            // a double tap to skip 10 s; the middle stays single-tap only, so it answers without the double-tap wait.
            HStack(spacing: 0) {
                skipZone(-10, engine: controller.engine)
                Color.clear.contentShape(Rectangle()).onTapGesture { toggleControls() }
                skipZone(10, engine: controller.engine)
            }
            .ignoresSafeArea()
            .sensoryFeedback(.impact(weight: .light), trigger: skipCount)
            .accessibilityHidden(true) // VoiceOver has the two 10 s buttons.

            if controller.engine.phase == .opening || controller.isAdvancing || controller.isStalled {
                ProgressView().controlSize(.large).tint(.white)
                    .transition(.opacity)
                    .allowsHitTesting(false)
            }
        }
    }

    /// The controls and the « épisode suivant » card: over the picture, or beside it when the device is folded.
    private func chrome(_ controller: PlayerController) -> some View {
        ZStack {
            if controlsVisible {
                controls(controller)
            }
            upNext(controller)
        }
    }

    private func controls(_ controller: PlayerController) -> some View {
        let engine = controller.engine
        return VStack(spacing: 0) {
            topBar(controller)
            // In the page, not a popover: a popover took the viewer's first tap on the player.
            TipView(ReducePlayerTip(), arrowEdge: .top)
                .frame(maxWidth: 360)
                .frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 0).allowsHitTesting(false)
            transport(engine)
            Spacer(minLength: 0).allowsHitTesting(false)
            bottomBar(controller, engine: engine)
        }
        .padding()
        .foregroundStyle(.white)
        .tint(.white)
        // Visual dim only: must not steal taps from the chrome or the clear toggle underneath.
        .background(Color.black.opacity(0.45).ignoresSafeArea().allowsHitTesting(false))
    }

    /// iPhone upright: six buttons leave the title a few letters, so it takes its own line under them.
    private var titleBelowButtons: Bool { horizontalSizeClass == .compact && verticalSizeClass == .regular }

    private func titleBlock(_ controller: PlayerController, lines: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(controller.session?.item.name ?? "").font(.headline).lineLimit(lines)
            if let subtitle = controller.session?.subtitle {
                Text(subtitle).font(.caption).lineLimit(1)
            }
        }
        .allowsHitTesting(false)
    }

    private func topBar(_ controller: PlayerController) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
            buttonRow(controller)
            if titleBelowButtons {
                titleBlock(controller, lines: 2)
                    // Lined up with the close glyph, not with its 44-point touch frame.
                    .padding(.horizontal, Theme.Spacing.s)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func buttonRow(_ controller: PlayerController) -> some View {
        HStack(spacing: Theme.Spacing.s) {
            Button {
                host.leave()
            } label: {
                Image(systemName: "xmark")
                    .font(.body.weight(.semibold))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Fermer")

            Button {
                ReducePlayerTip().invalidate(reason: .actionPerformed)
                host.isMinimized = true
            } label: {
                Image(systemName: "chevron.down")
                    .font(.body.weight(.semibold))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Réduire le lecteur")
            .accessibilityHint("Le film continue pendant que vous parcourez l'app")

            if !titleBelowButtons {
                titleBlock(controller, lines: 1)
            }

            Spacer(minLength: 0).allowsHitTesting(false)

            Button {
                showsCast = true
            } label: {
                CastGlyph(isActive: controller.engine.isCasting)
                    .frame(width: 22, height: 22)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Lire sur")
            .accessibilityValue(controller.engine.isCasting ? "Lecture sur \(controller.engine.castName ?? "un autre appareil")" : "")

            // Not while AirPlay takes the sound: the window has no content then (`PictureInPicture.sync`).
            if let pictureInPicture, controller.engine.offersPictureInPicture, !externalDisplay.isActive,
               externalDisplay.soundName == nil {
                Button { pictureInPicture.start() } label: {
                    Image(systemName: "pip.enter")
                        .font(.body.weight(.semibold))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Image dans l’image")
            }

            AirPlayButton(isOpen: $airPlayOpen)
                .frame(width: 44, height: 44)
                .accessibilityLabel("AirPlay")

            trackMenu(controller)
        }
    }

    private func transport(_ engine: VLCPlayerEngine) -> some View {
        HStack(spacing: Theme.Spacing.xl) {
            SkipButton(symbol: "gobackward.10", label: "Reculer de 10 secondes", turn: -1) {
                engine.seek(to: engine.currentTime - 10)
                interact()
            }

            Button {
                commitScrub(engine)
                engine.togglePlayPause()
                interact()
            } label: {
                Image(systemName: engine.phase == .paused ? "play.fill" : "pause.fill")
                    .font(.system(size: playGlyph))
                    .contentTransition(.symbolEffect(.replace))
                    .frame(minWidth: 64, minHeight: 64)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(engine.phase == .paused ? "Lecture" : "Pause")

            SkipButton(symbol: "goforward.10", label: "Avancer de 10 secondes", turn: 1) {
                engine.seek(to: engine.currentTime + 10)
                interact()
            }
        }
    }

    private func bottomBar(_ controller: PlayerController, engine: VLCPlayerEngine) -> some View {
        VStack(spacing: Theme.Spacing.xs) {
            timeline(engine)
            HStack {
                Button("Recommencer", systemImage: "arrow.counterclockwise") {
                    controller.restart()
                    interact()
                }
                Spacer(minLength: 0)
                // Not twice on screen: over the credits the card already offers it.
                if let next = controller.nextEpisode, !controller.showsNextEpisode {
                    Button(UpNext.nextTitle(next), systemImage: "forward.end.fill") { controller.playNextEpisode() }
                        .accessibilityLabel(UpNext.nextAccessibilityLabel(next))
                }
            }
            .font(.footnote.weight(.semibold))
            .buttonStyle(.plain)
            .frame(minHeight: 44)
        }
    }

    /// Over the credits, with or without the controls: « Épisode suivant » (fills, then starts it) or « Regarder le
    /// générique » (ADR 0064).
    /// During the opening titles: « Passer le générique », never automatic.
    /// After « Recommencer »: « Revenir à … » for a few seconds (ADR 0074).
    @ViewBuilder
    private func upNext(_ controller: PlayerController) -> some View {
        if let position = controller.restartUndoPosition {
            Button("Revenir à \(Self.format(position))", systemImage: "arrow.uturn.forward") { controller.undoRestart() }
                .buttonStyle(CreditsChoiceStyle())
                .padding(.trailing, Theme.Spacing.m)
                .padding(.bottom, controlsVisible ? 132 : 24)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .trailing)))
        } else if controller.showsSkipOpening {
            Button {
                controller.skipOpening()
            } label: {
                PlayerPill.skipOpening
            }
            .buttonStyle(.plain)
            .padding(.trailing, Theme.Spacing.m)
            .padding(.bottom, controlsVisible ? 132 : 24)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .trailing)))
        } else if let progress = controller.upNextProgress {
            HStack(spacing: Theme.Spacing.xs) {
                Button("Regarder le générique", systemImage: "list.and.film") { controller.dismissUpNext() }
                    .buttonStyle(CreditsChoiceStyle())
                if let next = controller.nextEpisode {
                    Button(UpNext.nextTitle(next), systemImage: "forward.end.fill") { controller.playNextEpisode() }
                        .buttonStyle(CreditsChoiceStyle(progress: progress))
                        .accessibilityLabel(UpNext.nextAccessibilityLabel(next))
                        .accessibilityValue(controller.upNextCountdownValue)
                }
            }
            .padding(.horizontal, Theme.Spacing.m)
            // Above the time bar and its buttons when the controls are up.
            .padding(.bottom, controlsVisible ? 132 : 24)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .trailing)))
        }
    }

    private func timeline(_ engine: VLCPlayerEngine) -> some View {
        let shown = scrubPosition ?? engine.currentTime
        return HStack(spacing: Theme.Spacing.s) {
            Text(Self.format(shown))
            Slider(
                value: Binding(get: { shown }, set: { moveScrub(to: $0, engine: engine) }),
                in: 0...max(engine.duration, 1)
            ) { editing in
                if editing {
                    interact()
                    return
                }
                commitScrub(engine)
            }
            .disabled(engine.duration <= 0)
            .accessibilityLabel("Position de lecture")
            Text("-" + Self.format(max(engine.duration - shown, 0)))
        }
        .font(.caption.monospacedDigit())
    }

    /// Audio and subtitles in one sheet (`MobileTrackSheet`): one button fewer in the bar, two clear sections inside.
    private func trackMenu(_ controller: PlayerController) -> some View {
        let engine = controller.engine
        // Always there, greyed while there is nothing to choose (or the file is still opening): a missing button
        // reads as a bug.
        let isEmpty = !(engine.audioTracks + engine.subtitleTracks).contains { $0.id >= 0 }
        return Button {
            showsTracks = true
        } label: {
            Image(systemName: "captions.bubble")
                .font(.title3)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isEmpty)
        .opacity(isEmpty ? 0.35 : 1)
        .accessibilityLabel("Audio et sous-titres")
    }

    /// One outer third of the picture: double tap skips, single tap toggles the controls like the middle.
    private func skipZone(_ seconds: Double, engine: VLCPlayerEngine) -> some View {
        Color.clear
            .contentShape(Rectangle())
            .onTapGesture(count: 2) {
                engine.seek(to: engine.currentTime + seconds)
                skipCount += 1
                withAnimation(.easeOut(duration: 0.12)) { skipFlash = seconds }
                let shown = skipCount
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(550))
                    // A newer double tap keeps its own flash on screen.
                    if shown == skipCount { withAnimation(.easeOut(duration: 0.25)) { skipFlash = nil } }
                }
            }
            .onTapGesture { toggleControls() }
            .overlay {
                if skipFlash == seconds {
                    Label(seconds < 0 ? "−10 s" : "+10 s", systemImage: seconds < 0 ? "gobackward.10" : "goforward.10")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .padding(.horizontal, Theme.Spacing.m)
                        .padding(.vertical, Theme.Spacing.s)
                        .background(.black.opacity(0.55), in: Capsule())
                        .transition(.opacity)
                        .allowsHitTesting(false)
                }
            }
    }

    /// The iOS 26 glass slider can drop its "editing ended" callback: the seek then also goes out once the finger
    /// rests, so the head never stays parked on a position the video did not reach.
    private func moveScrub(to position: Double, engine: VLCPlayerEngine) {
        scrubPosition = position
        scrubCommitTask?.cancel()
        scrubCommitTask = Task { @MainActor in
            do { try await Task.sleep(for: Self.scrubSettleDelay) } catch { return }
            commitScrub(engine)
        }
    }

    private func commitScrub(_ engine: VLCPlayerEngine) {
        scrubCommitTask?.cancel()
        scrubCommitTask = nil
        guard let target = scrubPosition else { return }
        engine.seek(to: target)
        scrubPosition = nil
        interact()
    }

    private func toggleControls() {
        if controlsVisible {
            hideControls()
        } else {
            interact()
        }
    }

    private func hideControls() {
        withAnimation(.easeOut(duration: 0.2)) { controlsVisible = false }
    }

    private func interact() {
        withAnimation(.easeOut(duration: 0.2)) { controlsVisible = true }
        lastInteraction = Date()
    }

    static func format(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        let (hours, minutes, secs) = (total / 3600, (total % 3600) / 60, total % 60)
        return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, secs) : String(format: "%d:%02d", minutes, secs)
    }
}

/// Holds the video on the phone, and takes it back when the AirPlay screen lets it go.
private struct MobileVideoSurface: UIViewRepresentable {
    let video: UIView
    let isOnTV: Bool

    func makeUIView(context: Context) -> UIView { UIView() }

    func updateUIView(_ container: UIView, context: Context) {
        guard !isOnTV, video.superview !== container else { return }
        video.removeFromSuperview()
        video.frame = container.bounds
        video.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        container.addSubview(video)
    }
}

/// A ±10 s button that answers the tap: the arrow turns 30° in its direction and springs back, with a tick.
/// Reduce Motion keeps the tick and a brief dip in opacity.
private struct SkipButton: View {
    let symbol: String
    let label: String
    /// -1 turns the arrow counter-clockwise (back), 1 clockwise (forward).
    let turn: Double
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var angle: Double = 0
    @State private var dimmed = false
    @State private var taps = 0

    var body: some View {
        Button {
            taps += 1
            action()
            if reduceMotion {
                dimmed = true
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(80))
                    withAnimation(.easeOut(duration: 0.2)) { dimmed = false }
                }
            } else {
                // Springs retarget from the current angle: tapping in bursts never restarts the turn from zero.
                // Two transactions on purpose: both changes in one tap merged into no movement at all.
                withAnimation(.spring(duration: 0.12, bounce: 0)) { angle = turn * 30 }
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(110))
                    withAnimation(.spring(duration: 0.5, bounce: 0.2)) { angle = 0 }
                }
            }
        } label: {
            Image(systemName: symbol)
                .font(.title)
                .rotationEffect(.degrees(angle))
                .opacity(dimmed ? 0.5 : 1)
                .frame(width: 56, height: 56)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.impact(weight: .light), trigger: taps)
        .accessibilityLabel(label)
    }
}

/// The system AirPlay button: its menu opens straight from the player, one level, as Apple's own player does.
private struct AirPlayButton: UIViewRepresentable {
    @Binding var isOpen: Bool

    func makeCoordinator() -> Coordinator { Coordinator(isOpen: $isOpen) }

    final class Coordinator: NSObject, AVRoutePickerViewDelegate {
        let isOpen: Binding<Bool>
        init(isOpen: Binding<Bool>) { self.isOpen = isOpen }
        func routePickerViewWillBeginPresentingRoutes(_ routePickerView: AVRoutePickerView) { isOpen.wrappedValue = true }
        func routePickerViewDidEndPresentingRoutes(_ routePickerView: AVRoutePickerView) { isOpen.wrappedValue = false }
    }

    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.delegate = context.coordinator
        view.prioritizesVideoDevices = true
        view.tintColor = .white
        view.activeTintColor = .white
        return view
    }
    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}

/// What the AirPlay question shows: the screen, what it surely plays, the source playing and a source it surely shows.
private struct AirPlayQuestion: Identifiable {
    let name: String
    let limits: String
    let format: String
    let alternative: StreamItem?
    let certain: Bool
    var id: String { name }
}
