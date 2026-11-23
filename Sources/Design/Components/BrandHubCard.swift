import SwiftUI

/// A streaming platform, studio or network in a home row (ADR 0042).
/// Platforms show their official icon whole, the way an app icon reads; studios and networks show their logo on a
/// light tile, since many of those logos are black on transparent.
struct BrandHubCard: View {
    let hub: BrandHub
    var size = Theme.Card.brandHubSize

    var body: some View {
        Group {
            if hub.category == .platform {
                BrandLogo(hub: hub, maxPixel: 400)
                    .frame(width: Theme.Card.platformIconSide, height: Theme.Card.platformIconSide)
                    .background(Theme.Palette.surface)
            } else {
                BrandLogo(hub: hub, maxPixel: 600)
                    .padding(.horizontal, Theme.Spacing.l)
                    .padding(.vertical, Theme.Spacing.m)
                    .frame(width: size.width, height: size.height)
                    .background(Theme.Palette.brandTile)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(hub.name)
    }
}

/// The hub's logo fitted to its frame, or its name when TMDB has no logo.
struct BrandLogo: View {
    let hub: BrandHub
    var maxPixel: CGFloat = 400

    var body: some View {
        if let logoURL = hub.logoURL {
            RemoteImage(url: logoURL, maxPixel: maxPixel, showsPlaceholder: false, contentMode: .fit)
        } else {
            Label(hub.name, systemImage: hub.systemSymbol)
                .font(.headline)
                .foregroundStyle(hub.category == .platform ? Theme.Palette.textPrimary : Color.black)
                .multilineTextAlignment(.center)
                .padding(Theme.Spacing.s)
        }
    }
}
