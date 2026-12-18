import SwiftUI

/// The film playing while the viewer browses the app, as a music app's bar: above the tab bar, the poster, the title,
/// the TV it plays on (or the episode), play/pause. A tap anywhere else opens the player again.
struct MobileMiniPlayer: View {
    let controller: PlayerController
    let expand: () -> Void

    private var detail: String? {
        let engine = controller.engine
        if let castName = engine.castName { return "Sur \(castName)" }
        if engine.isOnAirPlayVideo { return "Sur la TV en AirPlay" }
        return controller.session?.subtitle
    }

    var body: some View {
        let engine = controller.engine
        HStack(spacing: Theme.Spacing.s) {
            RemoteImage(url: controller.session?.item.posterURL, maxPixel: 150)
                .frame(width: 32, height: 48)
                .clipShape(.rect(cornerRadius: Theme.Radius.badge))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(controller.session?.item.name ?? "").font(.subheadline.weight(.semibold)).lineLimit(1)
                if let detail {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(Theme.Palette.textSecondary)
                        .lineLimit(1)
                }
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
        .padding(.horizontal, Theme.Spacing.xs)
        .padding(.vertical, Theme.Spacing.xs)
        .background(.regularMaterial, in: .rect(cornerRadius: Theme.Radius.card))
        .contentShape(.rect(cornerRadius: Theme.Radius.card))
        .onTapGesture(perform: expand)
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Ouvrir le lecteur", expand)
        .padding(.horizontal, Theme.Spacing.s)
        .padding(.bottom, Theme.Spacing.xs)
    }
}
