import SwiftUI

/// 2:3 poster. The title is only exposed to accessibility: posters carry their own title art.
struct PosterCard: View {
    let item: MediaItem
    @Environment(\.posterIsSeen) private var isSeen
    @Environment(\.isFocused) private var isFocused

    var body: some View {
        let seen = isSeen(item)
        // Opaque surface under the poster (same as AwardedMediaCard): focus scale + zoom
        // transition otherwise rasterize a transparent edge and square the corners.
        ZStack {
            Theme.Palette.surface
            RemoteImage(url: item.posterURL, maxPixel: Theme.Card.posterPixel)
        }
        .frame(width: Theme.Card.posterSize.width, height: Theme.Card.posterSize.height)
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .strokeBorder(Color.white.opacity(0.06), lineWidth: 1)
        }
        // A seen title fades, with the check so it does not rely on brightness alone; the focused one is shown whole.
        .opacity(seen && !isFocused ? Theme.Card.seenOpacity : 1)
        .overlay(alignment: .topTrailing) { if seen { WatchedBadge() } }
        .accessibilityLabel(item.name)
        .accessibilityValue(seen ? "Vu" : "")
    }
}

extension EnvironmentValues {
    /// Whether a poster's title was already seen: set once at the root from the library and the viewer's setting, so
    /// every row and grid follows it without each screen passing it down (ADR 0080).
    @Entry var posterIsSeen: (MediaItem) -> Bool = { _ in false }
}

/// 16:9 backdrop with title, subtitle and optional progress — used for "Reprendre la lecture".
struct LandscapeCard: View {
    let imageURL: URL?
    let title: String
    let subtitle: String?
    var progress: Double?
    var size = Theme.Card.landscapeSize
    /// An episode not seen yet, with spoilers hidden: the picture is blurred, the title stays readable.
    var blursImage = false

    var body: some View {
        RemoteImage(url: imageURL, maxPixel: size.width * Theme.pixelScale)
            .frame(width: size.width, height: size.height)
            .blur(radius: blursImage ? size.width / 24 : 0, opaque: true)
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                    Text(title).font(Theme.Typography.cardTitle).lineLimit(1)
                    if let subtitle {
                        Text(subtitle).font(Theme.Typography.caption).foregroundStyle(Theme.Palette.textSecondary).lineLimit(1)
                    }
                    if let progress {
                        ProgressBar(fraction: progress).padding(.top, Theme.Spacing.xxs)
                    }
                }
                .foregroundStyle(Theme.Palette.textPrimary)
                .padding(Theme.Spacing.m)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.Gradients.cardScrim)
            }
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
            .accessibilityElement(children: .combine)
    }
}

/// Top 10 tile: huge outlined rank number with the poster overlapping it.
struct Top10Card: View {
    let rank: Int
    let item: MediaItem

    var body: some View {
        HStack(alignment: .bottom, spacing: -36) {
            Text("\(rank)")
                .font(Theme.Typography.rank)
                .foregroundStyle(Theme.Palette.canvas)
                .shadow(color: Theme.Palette.textSecondary, radius: 0, x: 2, y: 2)
                .shadow(color: Theme.Palette.textSecondary, radius: 0, x: -2, y: -2)
                .shadow(color: Theme.Palette.textSecondary, radius: 0, x: 2, y: -2)
                .shadow(color: Theme.Palette.textSecondary, radius: 0, x: -2, y: 2)
                .offset(y: 34)
                .accessibilityHidden(true)
            PosterCard(item: item)
        }
        .accessibilityLabel("Numéro \(rank) : \(item.name)")
    }
}
