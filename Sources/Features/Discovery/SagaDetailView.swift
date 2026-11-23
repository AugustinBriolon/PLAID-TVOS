import SwiftUI

/// Saga page: the saga's own artwork as a hero, then a row of its films in release order (ADR 0043).
struct SagaDetailView: View {
    @State private var saga: SagaCollection
    @State private var state: LoadState = .idle
    /// The film with the focus; the page opens on the first one, not on whichever lies under the hero.
    @FocusState private var focusedFilm: String?
    private let service: MediaProviding

    init(saga: SagaCollection, service: MediaProviding = MediaService()) {
        self._saga = State(initialValue: saga)
        self.service = service
    }

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
                hero
                switch state {
                case .idle, .loading:
                    ShelfSkeleton()
                case .failed(let message):
                    StateView(kind: .error(message) { Task { await load() } })
                        .frame(height: 360)
                case .loaded:
                    films
                }
            }
            .padding(.bottom, Theme.Spacing.xxl)
        }
        .scrollIndicators(.hidden)
        .ignoresSafeArea(edges: .top)
        .background(Theme.Palette.canvas)
        .task {
            await load()
            focusedFilm = saga.parts.first?.id
        }
        .navigationDestination(for: MediaItem.self) { DetailView(item: $0) }
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            Spacer(minLength: 0)
            Text(saga.displayName)
                .font(Theme.Typography.billboardTitle)
                .tracking(Theme.Typography.displayTracking)
                .foregroundStyle(Theme.Palette.textPrimary)
                .lineLimit(2)
            Text(summaryLine)
                .font(Theme.Typography.meta)
                .foregroundStyle(Theme.Palette.textSecondary)
            if let overview = saga.overview, !overview.isEmpty {
                Text(overview)
                    .font(Theme.Typography.body)
                    .foregroundStyle(Theme.Palette.textPrimary)
                    .frame(maxWidth: Theme.Layout.synopsisWidth, alignment: .leading)
                    .lineLimit(3)
            }
        }
        .padding(.horizontal, Theme.Spacing.gutter)
        .padding(.bottom, Theme.Spacing.m)
        .frame(maxWidth: .infinity, minHeight: Theme.Layout.sagaHeroHeight, alignment: .bottomLeading)
        .background(alignment: .top) {
            BakedBackdrop(url: saga.backdropURL, dimming: 0.3)
                .frame(height: Theme.Layout.backdropHeight)
                .ignoresSafeArea()
        }
    }

    private var summaryLine: String {
        let count = saga.parts.isEmpty ? saga.partsCount : saga.parts.count
        return ["\(count) film\(count > 1 ? "s" : "")", saga.yearSpan].compactMap { $0 }.joined(separator: " · ")
    }

    private var films: some View {
        ShelfRow("Dans l'ordre de sortie", items: Array(saga.parts.enumerated()), id: \.element.id) { index, movie in
            SagaMovieCard(number: index + 1, movie: movie, focus: $focusedFilm)
        }
    }

    private func load() async {
        if !saga.parts.isEmpty {
            state = .loaded
            return
        }
        state = .loading
        let language = AppPreferences.shared.metadataLanguage
        if let full = await service.fetchCollection(collectionID: saga.tmdbCollectionID, language: language) {
            saga = full
            state = .loaded
        } else {
            state = .failed("Impossible de charger les films de la saga.")
        }
    }
}

/// A film of the saga: the poster holds the focus, its number, title and year sit below it.
private struct SagaMovieCard: View {
    let number: Int
    let movie: MediaItem
    let focus: FocusState<String?>.Binding
    private var isFocused: Bool { focus.wrappedValue == movie.id }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            NavigationLink(value: movie) {
                PosterCard(item: movie)
            }
            .buttonStyle(CardFocusStyle())
            .focused(focus, equals: movie.id)

            HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.s) {
                Text("\(number)")
                    .font(Theme.Typography.rowTitle.monospacedDigit())
                    .foregroundStyle(Theme.Palette.textTertiary)
                VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                    Text(movie.name)
                        .font(Theme.Typography.cardTitle)
                        .foregroundStyle(isFocused ? Theme.Palette.textPrimary : Theme.Palette.textSecondary)
                        .lineLimit(2)
                    if let year = movie.releaseInfo, !year.isEmpty {
                        Text(year)
                            .font(Theme.Typography.caption)
                            .foregroundStyle(Theme.Palette.textTertiary)
                    }
                }
            }
            // Same height under every poster: the row aligns its cards by their bottom edge.
            .frame(width: Theme.Card.posterSize.width, height: 96, alignment: .topLeading)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Film \(number) : \(movie.name)")
    }
}
