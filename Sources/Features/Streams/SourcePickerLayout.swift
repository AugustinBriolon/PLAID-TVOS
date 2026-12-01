import CoreGraphics

/// The picker's two columns, sized from the room it is given, never from its content: a long title or forty sources
/// can no longer push the box past the screen (the sheet it used to live in grew with its content).
struct SourcePickerLayout: Equatable {
    let sidebarWidth: CGFloat
    let gap: CGFloat
    let listWidth: CGFloat

    static let sidebarRange: ClosedRange<CGFloat> = 400...520
    /// The list needs this much for the resolution tile, two lines of specs and the size column.
    static let minimumListWidth: CGFloat = 860

    /// `available` is the picker's own area: tvOS gives a full-screen cover the screen inside its safe margins
    /// (1760 × 960 pt on every Apple TV).
    init(available width: CGFloat, gap: CGFloat = Theme.Spacing.xl) {
        let sidebar = min(max(width * 0.3, Self.sidebarRange.lowerBound), Self.sidebarRange.upperBound)
        // A narrow area shrinks the sidebar before the list: the list carries the choice.
        let list = max(width - sidebar - gap, Self.minimumListWidth)
        self.sidebarWidth = max(min(sidebar, width - gap - list), 0)
        self.gap = gap
        self.listWidth = width - self.sidebarWidth - gap
    }
}
