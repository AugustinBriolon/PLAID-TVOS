import SwiftUI
import TipKit

/// The film playing while the viewer browses the app, as a music app's bar: the poster, the title, where it plays,
/// play/pause. A tap anywhere else opens the player again, which grows out of this bar (`zoomID`).
/// From iOS 26.1 it sits in the tab bar's own accessory slot, in Liquid Glass (`MobileRootView`); before, on a capsule
/// of its own above the tab bar.
struct MobileMiniPlayer: View {
    static let zoomID = "nowPlaying"

    let controller: PlayerController
    /// The tab bar is folded on scroll (iOS 26): the bar shares its row, room for the title only.
    var isInline = false
    let expand: () -> Void

    private var detail: String? {
        let engine = controller.engine
        if let castName = engine.castName { return "Sur \(castName)" }
        if engine.isOnAirPlayVideo { return "Sur la TV en AirPlay" }
        return controller.session?.subtitle ?? "Sur cet iPhone"
    }

    var body: some View {
        let engine = controller.engine
        HStack(spacing: Theme.Spacing.s) {
            RemoteImage(url: controller.session?.item.posterURL, maxPixel: 120)
                .frame(width: 30, height: 30)
                .clipShape(.rect(cornerRadius: Theme.Radius.badge))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(controller.session?.item.name ?? "").font(.subheadline.weight(.semibold)).lineLimit(1)
                if !isInline, let detail {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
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
            .disabled(engine.phase != .playing && engine.phase != .paused)
            .accessibilityLabel(engine.phase == .playing ? "Pause" : "Lecture")
        }
        .padding(.leading, Theme.Spacing.s)
        .padding(.trailing, Theme.Spacing.xxs)
        .contentShape(Rectangle())
        .onTapGesture(perform: expand)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Lecture en cours")
        .accessibilityAction(named: "Ouvrir le lecteur", expand)
    }
}

/// Said once, on the player's « réduire » button: what the bar is, against Picture in Picture, which keeps the picture
/// over other apps.
struct ReducePlayerTip: Tip {
    /// Over a film: a few times at most, then never again.
    var options: [any TipOption] { [Tips.MaxDisplayCount(3)] }
    var title: Text { Text("Réduire le lecteur") }
    var message: Text? {
        Text("Le film continue en bas de l'écran pendant que vous parcourez Plaid. L'image dans l'image, elle, garde la vidéo par-dessus les autres apps.")
    }
}
