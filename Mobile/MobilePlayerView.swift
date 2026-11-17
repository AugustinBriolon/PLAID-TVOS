import SwiftUI

/// Touch player over the Apple TV app's `PlayerController` (candidate fallback, resume, default tracks, next episode).
struct MobilePlayerView: View {
    @Environment(PlaybackCoordinator.self) private var playback
    @State private var controller: PlayerController?
    @State private var controlsVisible = true
    /// Position under the finger while the slider is dragged; the engine seeks once on release.
    @State private var scrubPosition: Double?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let controller {
                MobileVideoSurface(view: controller.engine.videoView)
                    .ignoresSafeArea()
                    .onTapGesture { withAnimation { controlsVisible.toggle() } }
                if controller.engine.phase == .opening { ProgressView().controlSize(.large).tint(.white) }
                if controlsVisible { controls(controller) }
            }
        }
        .persistentSystemOverlays(.hidden)
        .task(id: playback.session?.id) {
            guard let session = playback.session else { return }
            let controller = controller ?? PlayerController(playback: playback)
            self.controller = controller
            controller.load(session)
        }
        .onDisappear { controller?.close() }
    }

    private func controls(_ controller: PlayerController) -> some View {
        let engine = controller.engine
        return VStack {
            HStack {
                Button("Fermer", systemImage: "xmark") { controller.close() }
                    .labelStyle(.iconOnly)
                VStack(alignment: .leading) {
                    Text(controller.session?.item.name ?? "").font(.headline)
                    if let subtitle = controller.session?.subtitle { Text(subtitle).font(.caption) }
                }
                Spacer()
                trackMenu("Audio", symbol: "speaker.wave.2", tracks: engine.audioTracks, selected: engine.selectedAudioID, select: engine.selectAudio)
                trackMenu("Sous-titres", symbol: "captions.bubble", tracks: engine.subtitleTracks, selected: engine.selectedSubtitleID, select: engine.selectSubtitle)
            }
            Spacer()
            HStack(spacing: Theme.Spacing.xl) {
                Button("Reculer de 10 secondes", systemImage: "gobackward.10") { engine.seek(to: engine.currentTime - 10) }
                Button(engine.phase == .paused ? "Lecture" : "Pause", systemImage: engine.phase == .paused ? "play.fill" : "pause.fill") {
                    engine.togglePlayPause()
                }
                .font(.system(size: 44))
                Button("Avancer de 10 secondes", systemImage: "goforward.10") { engine.seek(to: engine.currentTime + 10) }
            }
            .labelStyle(.iconOnly)
            .font(.title)
            Spacer()
            if controller.showsNextEpisode, let next = controller.nextEpisode {
                Button("Épisode suivant · \(next.code)", systemImage: "forward.end.fill") { controller.playNextEpisode() }
                    .buttonStyle(.borderedProminent)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            timeline(engine)
        }
        .padding()
        .foregroundStyle(.white)
        .tint(.white)
        .background(Color.black.opacity(0.45).ignoresSafeArea().allowsHitTesting(false))
    }

    private func timeline(_ engine: VLCPlayerEngine) -> some View {
        let shown = scrubPosition ?? engine.currentTime
        return HStack(spacing: Theme.Spacing.s) {
            Text(Self.format(shown))
            Slider(
                value: Binding(get: { shown }, set: { scrubPosition = $0 }),
                in: 0...max(engine.duration, 1)
            ) { editing in
                guard !editing, let target = scrubPosition else { return }
                engine.seek(to: target)
                scrubPosition = nil
            }
            .disabled(engine.duration <= 0)
            .accessibilityLabel("Position de lecture")
            Text("-" + Self.format(max(engine.duration - shown, 0)))
        }
        .font(.caption.monospacedDigit())
    }

    private func trackMenu(_ title: String, symbol: String, tracks: [MediaTrack], selected: Int32, select: @escaping (Int32) -> Void) -> some View {
        Menu {
            Picker(title, selection: Binding(get: { selected }, set: select)) {
                ForEach(tracks) { Text($0.name).tag($0.id) }
            }
        } label: {
            Label(title, systemImage: symbol).labelStyle(.iconOnly)
        }
        .disabled(tracks.isEmpty)
        .font(.title3)
        .padding(.leading, Theme.Spacing.s)
    }

    static func format(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        let (hours, minutes, secs) = (total / 3600, (total % 3600) / 60, total % 60)
        return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, secs) : String(format: "%d:%02d", minutes, secs)
    }
}

private struct MobileVideoSurface: UIViewRepresentable {
    let view: UIView
    func makeUIView(context: Context) -> UIView { view }
    func updateUIView(_ uiView: UIView, context: Context) {}
}
