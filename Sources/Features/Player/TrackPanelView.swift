import SwiftUI

/// Everything in the player that can hold focus.
enum PlayerFocus: Hashable {
    case surface
    case audioButton, subtitleButton, restartButton, nextEpisodeButton
    /// The two choices over the end credits (ADR 0064).
    case watchCredits, nextEpisodeCard
    /// « Revenir à … » after « Recommencer ».
    case undoRestart
    case audioTrack(Int32), subtitleTrack(Int32)
    case subtitleEarlier, subtitleLater
}

enum TrackColumn: Equatable {
    case audio, subtitles
}

/// Audio and subtitle picker. Plain buttons instead of a system `Menu`: on the Apple TV the system
/// popover ignored many remote clicks (measured: GameController saw every click, the Menu opened on
/// roughly one in ten) while plain buttons reacted every time.
struct TrackPanelView: View {
    let engine: VLCPlayerEngine
    let focus: FocusState<PlayerFocus?>.Binding
    /// The viewer's pick: the controller applies it and remembers it for the next resume.
    let selectAudio: (Int32) -> Void
    let selectSubtitle: (Int32) -> Void
    /// One step of the subtitle offset: -1 earlier, +1 later.
    let moveSubtitleDelay: (Int) -> Void
    /// Keeps the shared player idle timer alive while browsing or picking tracks.
    var onInteract: () -> Void = {}

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Spacing.l) {
            column("Audio", symbol: "speaker.wave.2", tracks: engine.audioTracks, selected: engine.selectedAudioID,
                   allowsOff: false, focusValue: { .audioTrack($0) }) {
                selectAudio($0)
                onInteract()
            }
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                column("Sous-titres", symbol: "captions.bubble", tracks: engine.subtitleTracks, selected: engine.selectedSubtitleID,
                       allowsOff: true, focusValue: { .subtitleTrack($0) }) {
                    selectSubtitle($0)
                    onInteract()
                }
                if engine.selectedSubtitleID >= 0 { delayRow }
            }
        }
        .padding(Theme.Spacing.l)
        // Solid, not a blur material: blurring live video is expensive on the Apple TV HD.
        .background(Color.black.opacity(0.9), in: RoundedRectangle(cornerRadius: Theme.Radius.panel, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: Theme.Radius.panel, style: .continuous).strokeBorder(Theme.Palette.surfaceRaised, lineWidth: 1) }
    }

    private func column(_ title: String, symbol: String, tracks: [MediaTrack], selected: Int32, allowsOff: Bool,
                        focusValue: @escaping (Int32) -> PlayerFocus, select: @escaping (Int32) -> Void) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Label(title, systemImage: symbol)
                .font(Theme.Typography.cardTitle)
                .foregroundStyle(Theme.Palette.textSecondary)
                .padding(.horizontal, Theme.Spacing.s)
            ScrollView {
                LazyVStack(spacing: Theme.Spacing.xs) {
                    if allowsOff {
                        row("Désactivés", flag: nil, isSelected: selected < 0, focusValue: focusValue(-1)) { select(-1) }
                    }
                    let shown = tracks.filter { $0.id >= 0 }
                    // Titles over the file's order, as the player remembers them; shown French first, by language.
                    let titles = TrackDisplay.titles(for: shown)
                    ForEach(TrackDisplay.ordered(shown)) { track in
                        row(titles[track.id] ?? track.name, flag: TrackDisplay.flag(for: track), isSelected: track.id == selected, focusValue: focusValue(track.id)) {
                            select(track.id)
                        }
                    }
                }
                // Room for the focused row's 1.03 scale inside the clip: without clipping, a list longer than the
                // panel drew its rows over the panel's edge.
                .padding(.vertical, Theme.Spacing.xs)
                .padding(.horizontal, Theme.Spacing.s)
            }
        }
        .frame(width: 540)
        .frame(maxHeight: 420)
        .focusSection()
    }

    /// « Décalage »: shifts the lines when they come before or after the voices.
    private var delayRow: some View {
        HStack(spacing: Theme.Spacing.s) {
            delayButton("Plus tôt", systemImage: "minus", steps: -1, focusValue: .subtitleEarlier)
            VStack(spacing: Theme.Spacing.xxs) {
                Text("Décalage").font(Theme.Typography.caption).foregroundStyle(Theme.Palette.textSecondary)
                Text(SubtitleDelay.title(engine.subtitleDelay))
                    .font(Theme.Typography.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Theme.Palette.textPrimary)
                    .contentTransition(.numericText())
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Décalage des sous-titres")
            .accessibilityValue(SubtitleDelay.spokenValue(engine.subtitleDelay))
            delayButton("Plus tard", systemImage: "plus", steps: 1, focusValue: .subtitleLater)
        }
        .padding(.horizontal, Theme.Spacing.s)
        .frame(width: 540)
        .focusSection()
    }

    private func delayButton(_ title: String, systemImage: String, steps: Int, focusValue: PlayerFocus) -> some View {
        Button {
            moveSubtitleDelay(steps)
            onInteract()
        } label: {
            Image(systemName: systemImage).font(.system(size: 24, weight: .bold)).frame(width: 64, height: 32)
        }
        .buttonStyle(TrackRowStyle())
        .frame(width: 120)
        .focused(focus, equals: focusValue)
        .accessibilityLabel(title)
    }

    private func row(_ title: String, flag: String?, isSelected: Bool, focusValue: PlayerFocus, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Theme.Spacing.s) {
                // Same width with or without a flag, so the names line up.
                Text(flag ?? "").frame(width: 44, alignment: .leading)
                    .accessibilityHidden(true)
                Text(title).lineLimit(2).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if isSelected { Image(systemName: "checkmark").font(.system(size: 22, weight: .bold)) }
            }
        }
        .buttonStyle(TrackRowStyle())
        .focused(focus, equals: focusValue)
    }
}

private struct TrackRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        TrackRowBody(configuration: configuration)
    }
}

private struct TrackRowBody: View {
    let configuration: ButtonStyleConfiguration
    @Environment(\.isFocused) private var isFocused
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        configuration.label
            .font(Theme.Typography.caption.weight(.semibold))
            .foregroundStyle(isFocused ? Color.black : Theme.Palette.textPrimary)
            .padding(.horizontal, Theme.Spacing.m)
            .padding(.vertical, Theme.Spacing.s)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isFocused ? Color.white : Theme.Palette.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.button, style: .continuous))
            .scaleEffect(Theme.Motion.scale(focused: isFocused, pressed: configuration.isPressed, focusScale: 1.03, reduceMotion: reduceMotion))
            .animation(Theme.Motion.focus, value: isFocused)
            .animation(Theme.Motion.press, value: configuration.isPressed)
    }
}
