import SwiftUI

/// Titled horizontal row of focusable cards with leading overflow clipping and a smooth left fade.
struct ShelfRow<Data: RandomAccessCollection, ID: Hashable, Card: View, Accessory: View>: View {
    let title: String
    let items: Data
    let id: KeyPath<Data.Element, ID>
    /// Trailing end of the title line, such as a button for the whole row.
    let accessory: Accessory
    @ViewBuilder let card: (Data.Element) -> Card
    /// A card the row opens scrolled to (an episode reached from the calendar).
    var scrollTarget: ID?

    init(_ title: String, items: Data, id: KeyPath<Data.Element, ID>, @ViewBuilder accessory: () -> Accessory,
         @ViewBuilder card: @escaping (Data.Element) -> Card) {
        self.title = title
        self.items = items
        self.id = id
        self.accessory = accessory()
        self.card = card
    }

    /// The focus is on one of the row's cards or on its accessory.
    @FocusState private var isActive: Bool

    private static var trailingOverscan: CGFloat { 90 }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            HStack(alignment: .center) {
                Text(title)
                    .font(Theme.Typography.rowTitle)
                    .foregroundStyle(Theme.Palette.textPrimary)
                Spacer(minLength: Theme.Spacing.l)
                accessory
            }
            .padding(.horizontal, Theme.Spacing.gutter)
            // Full width: « up » from any card reaches the accessory at the far right, not only from the card under it.
            .focusSection()
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .bottom, spacing: Theme.Spacing.cardGap) {
                        ForEach(items, id: id) { card($0) }
                    }
                    .padding(.leading, Theme.Spacing.gutter)
                    .padding(.trailing, Theme.Spacing.gutter + Self.trailingOverscan)
                    .padding(.top, Theme.Spacing.l + Theme.Spacing.xs)
                    .padding(.bottom, Theme.Spacing.xl + Theme.Spacing.xxs)
                }
                .onChange(of: scrollTarget, initial: true) { _, target in
                    guard let target, let index = items.firstIndex(where: { $0[keyPath: id] == target }) else { return }
                    // To the card before it: the leading edge of the row is under the fade and the left margin, so the
                    // card itself would stop there; behind its neighbour it lands where the first card of a row does.
                    let anchor = index > items.startIndex ? items[items.index(before: index)][keyPath: id] : target
                    proxy.scrollTo(anchor, anchor: .leading)
                }
            }
            .scrollIndicators(.hidden)
            .padding(.trailing, -Self.trailingOverscan)
            .horizontalEdgeFade()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .focusSection()
        .focused($isActive)
        .environment(\.shelfRowIsActive, isActive)
    }
}

extension EnvironmentValues {
    /// Whether the focus is in the enclosing row: « Voir tout » takes the focus only then, so coming down a page
    /// lands on a row's cards, never on the link above them.
    @Entry var shelfRowIsActive = true
}

extension ShelfRow {
    /// The row opens scrolled to the card with this id.
    func scrolled(to target: ID?) -> Self {
        var row = self
        row.scrollTarget = target
        return row
    }
}

extension View {
    /// Clips scrolled content on the leading edge and dissolves it with an opacity gradient
    /// so cards scrolling left never overlap adjacent floating chrome such as `NavRail`.
    func horizontalEdgeFade(leadingWidth: CGFloat = Theme.Spacing.gutter) -> some View {
        clipped()
            .mask {
                HStack(spacing: 0) {
                    if leadingWidth > 0 {
                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0.0),
                                .init(color: .black.opacity(0.08), location: 0.20),
                                .init(color: .black.opacity(0.45), location: 0.55),
                                .init(color: .black.opacity(0.85), location: 0.82),
                                .init(color: .black, location: 1.0)
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        .frame(width: leadingWidth)
                    }
                    Rectangle().fill(.black)
                }
            }
    }
}

extension ShelfRow where Accessory == EmptyView {
    init(_ title: String, items: Data, id: KeyPath<Data.Element, ID>, @ViewBuilder card: @escaping (Data.Element) -> Card) {
        self.init(title, items: items, id: id, accessory: { EmptyView() }, card: card)
    }
}

extension ShelfRow where Data.Element: Identifiable, ID == Data.Element.ID {
    init(_ title: String, items: Data, @ViewBuilder accessory: () -> Accessory, @ViewBuilder card: @escaping (Data.Element) -> Card) {
        self.init(title, items: items, id: \.id, accessory: accessory, card: card)
    }
}

extension ShelfRow where Data.Element: Identifiable, ID == Data.Element.ID, Accessory == EmptyView {
    init(_ title: String, items: Data, @ViewBuilder card: @escaping (Data.Element) -> Card) {
        self.init(title, items: items, id: \.id, accessory: { EmptyView() }, card: card)
    }
}
