import SwiftUI

/// iPhone Duo (HIG « Designing for iPhone Duo »): `primary` drawn over `secondary` as usual, the two moving to either
/// side of the fold when the inner display is partially folded. Before iOS 27.1, a plain overlay.
struct FoldAwareOverlay<Primary: View, Secondary: View>: View {
    @ViewBuilder var primary: Primary
    @ViewBuilder var secondary: Secondary

    var body: some View {
        if #available(iOS 27.1, *) {
            ArrangementView { primary } secondary: { secondary }
                .arrangementViewStyle(.overlay)
        } else {
            ZStack { secondary; primary }
        }
    }
}

/// iPhone Duo inner display or iPad, wider than tall: two panes side by side, the fold between them. Anywhere else,
/// the single column the phone has always had.
struct WideSplit<Primary: View, Secondary: View, Single: View>: View {
    @ViewBuilder var primary: Primary
    @ViewBuilder var secondary: Secondary
    /// The layout used when the screen is not wide (iPhone, portrait, Duo closed).
    @ViewBuilder var single: Single
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        GeometryReader { proxy in
            if sizeClass == .regular, proxy.size.width > proxy.size.height * 1.2 {
                split
            } else {
                single
            }
        }
    }

    @ViewBuilder private var split: some View {
        if #available(iOS 27.1, *) {
            ArrangementView { primary } secondary: { secondary }
                .arrangementViewStyle(.split.axes(.horizontal))
        } else {
            HStack(spacing: 0) {
                primary.frame(maxWidth: .infinity)
                secondary.frame(maxWidth: .infinity)
            }
        }
    }
}

extension View {
    /// Calls `action` with whether the inner display is partially folded (a division reserved region is active),
    /// and again when that changes. Always `false` before iOS 27.1 and on devices without a fold.
    func onFoldChange(_ action: @escaping (Bool) -> Void) -> some View {
        background {
            GeometryReader { proxy in
                let folded = Self.isFolded(proxy)
                Color.clear
                    .onAppear { action(folded) }
                    .onChange(of: folded) { _, value in action(value) }
            }
        }
    }

    private static func isFolded(_ proxy: GeometryProxy) -> Bool {
        if #available(iOS 27.1, *) {
            return proxy.reservedRegions(kind: .division).contains(where: \.isActive)
        }
        return false
    }
}

/// A grid of columns at least `minimum` wide, an even number of them on a wide screen (see `GridLayout`).
struct EvenColumnGrid<Content: View>: View {
    let minimum: CGFloat
    var spacing: CGFloat = Theme.Spacing.s
    var rowSpacing: CGFloat = Theme.Spacing.s
    @ViewBuilder var content: Content
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var width: CGFloat = 0

    var body: some View {
        let count = GridLayout.columnCount(width: width, minimum: minimum, spacing: spacing, even: sizeClass == .regular)
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: spacing), count: count), spacing: rowSpacing) {
            content
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}
