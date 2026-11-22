import CoreGraphics

/// Sizes the "Qui regarde ?" cards so every profile (and the "Ajouter" card) fits on one centred row,
/// from one profile up to the maximum of six.
enum ProfileGridLayout {
    static let maxCardWidth: CGFloat = 260
    /// Room for the row on the 1920 pt canvas, clear of the rail and of the safe-area margins.
    static let rowWidth: CGFloat = 1600
    /// The avatar disc is the card minus the ring and its padding.
    static let avatarInset: CGFloat = 40

    static func cardWidth(slots: Int, spacing: CGFloat, rowWidth: CGFloat = rowWidth) -> CGFloat {
        let count = CGFloat(max(slots, 1))
        return min(maxCardWidth, ((rowWidth - (count - 1) * spacing) / count).rounded(.down))
    }

    /// How much smaller than a full-size card everything inside it is drawn.
    static func scale(cardWidth: CGFloat) -> CGFloat { cardWidth / maxCardWidth }
}
