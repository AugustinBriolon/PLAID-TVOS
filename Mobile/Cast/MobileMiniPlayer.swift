import SwiftUI

/// The film playing on a TV while the viewer browses the app: above the tab bar, the title, the TV, play/pause.
/// A tap anywhere else opens the player again.
struct MobileMiniPlayer: View {
    let controller: PlayerController
    let expand: () -> Void

    var body: some View {
        let engine = controller.engine
        HStack(spacing: Theme.Spacing.s) {
            CastGlyph(isActive: true)
                .frame(width: 22, height: 22)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(controller.session?.item.name ?? "").font(.subheadline.weight(.semibold)).lineLimit(1)
                Text("Sur \(engine.castName ?? "la TV")")
                    .font(.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Button {
                engine.togglePlayPause()
            } label: {
                Image(systemName: engine.phase == .playing ? "pause.fill" : "play.fill")
                    .font(.title3)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(engine.phase == .opening)
            .accessibilityLabel(engine.phase == .playing ? "Pause" : "Lecture")
        }
        .foregroundStyle(Theme.Palette.textPrimary)
        .padding(.leading, Theme.Spacing.m)
        .padding(.trailing, Theme.Spacing.xs)
        .padding(.vertical, Theme.Spacing.xxs)
        .background(.regularMaterial, in: .rect(cornerRadius: Theme.Radius.card))
        .contentShape(.rect(cornerRadius: Theme.Radius.card))
        .onTapGesture(perform: expand)
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Ouvrir le lecteur", expand)
        .padding(.horizontal, Theme.Spacing.s)
        .padding(.bottom, Theme.Spacing.xs)
    }
}
