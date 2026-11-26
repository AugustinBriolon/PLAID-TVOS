import CoreGraphics

/// Column counts for poster and profile grids.
enum GridLayout {
    /// As many columns of at least `minimum` as `width` holds. With `even`, one fewer when that is odd: on iPhone Duo
    /// partially folded the fold then falls between two columns, not through a poster (HIG « Designing for iPhone Duo »).
    static func columnCount(width: CGFloat, minimum: CGFloat, spacing: CGFloat, even: Bool) -> Int {
        let fitting = max(1, Int(((width + spacing) / (minimum + spacing)).rounded(.down)))
        return even && fitting > 2 && fitting % 2 == 1 ? fitting - 1 : fitting
    }
}
