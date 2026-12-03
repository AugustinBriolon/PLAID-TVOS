import SwiftUI

/// « Voir tout » at the end of a row: a tile the size of the row's cards that opens the row's own page (ADR 0072), as
/// Stremio's rows end on « See more ».
struct SeeAllTile<Value: Hashable>: View {
    let value: Value
    var size: CGSize = Theme.Card.posterSize

    var body: some View {
        NavigationLink(value: value) {
            VStack(spacing: Theme.Spacing.s) {
                Image(systemName: "arrow.right.circle")
                    .font(.system(size: 56, weight: .regular))
                Text("Voir tout")
                    .font(Theme.Typography.cardTitle)
            }
            .foregroundStyle(Theme.Palette.textPrimary)
            .frame(width: size.width, height: size.height)
            .background(Theme.Palette.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        }
        .buttonStyle(CardFocusStyle(showsRing: true))
        .accessibilityLabel("Voir tout")
    }
}
