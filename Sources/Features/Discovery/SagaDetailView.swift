import SwiftUI

/// Saga page: the saga's own artwork as a hero, then a row of its films in release order (ADR 0043), or in the
/// order of the story when the saga has one (ADR 0044).
struct SagaDetailView: View {
    @State private var saga: SagaCollection
    @State private var state: LoadState = .idle
    /// The film with the focus; the page opens on the first one, not on whichever lies under the hero.
    @FocusState private var focusedFilm: String?
    @State private var order: SagaOrder = .release
    @State private var orderFocusTask: Task<Void, Never>?
    /// Set for a saga seen as a universe: its titles in both orders replace the collection's films.
    @State private var story: SagaTimelineViewModel?
    private let service: MediaProviding

    init(saga: SagaCollection, service: MediaProviding = MediaService()) {
        self._saga = State(initialValue: saga)
        self._story = State(initialValue: SagaTimeline.forCollection(saga.tmdbCollectionID).map { SagaTimelineViewModel(timeline: $0, service: service) })
        self.service = service
    }

    private var entries: [SagaEntry] {
        story?.entries(order) ?? saga.parts.map { SagaEntry(item: $0, kind: nil, importance: nil, opensTitle: true) }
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
                    if story != nil { orderPicker }
                    if let advice = story?.timeline.advice {
                        Label(advice, systemImage: "lightbulb")
                            .font(Theme.Typography.caption)
                            .foregroundStyle(Theme.Palette.textSecondary)
                            .padding(.horizontal, Theme.Spacing.gutter)
                    }
                    films
                }
            }
            .padding(.bottom, Theme.Spacing.xxl)
        }
        .scrollIndicators(.hidden)
        .ignoresSafeArea(edges: .top)
        .background(Theme.Palette.canvas)
        // Both at once, as on iPhone: the story order no longer waits for the films.
        .task {
            async let storyLoaded: Void? = story?.load()
            await load()
            _ = await storyLoaded
            focusedFilm = entries.first?.id
        }
        // Picking an order takes the viewer to its first title: going down from the right pill landed on the second.
        // The row is rebuilt for the new order (`.id(order)`): its first title is focused once it exists, retried.
        .onChange(of: order) {
            guard let first = entries.first?.id else { return }
            FocusRestorer.schedule(target: first, focus: $focusedFilm, currentTask: &orderFocusTask,
                                   isStillPending: { focusedFilm != first }, onExhausted: {})
        }
        .navigationDestination(for: MediaItem.self) { DetailView(item: $0) }
        .navigationDestination(for: SagaSeasonRoute.self) { DetailView(item: $0.item, season: $0.season) }
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            Spacer(minLength: 0)
            Text(saga.displayName)
                .font(Theme.Typography.billboardTitle)
                .tracking(Theme.Typography.displayTracking)
                .foregroundStyle(Theme.Palette.textPrimary)
                .lineLimit(2)
            Text(story?.summary ?? summaryLine)
                .font(Theme.Typography.meta)
                .foregroundStyle(Theme.Palette.textSecondary)
            if let overview = story?.timeline.overview ?? saga.overview, !overview.isEmpty {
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

    /// Two pills, the chosen one filled: a segmented control is hard to read with a remote.
    private var orderPicker: some View {
        HStack(spacing: Theme.Spacing.m) {
            ForEach([SagaOrder.release, .story], id: \.self) { choice in
                Button {
                    order = choice
                } label: {
                    Text(choice == .release ? "Ordre de sortie" : story?.timeline.storyLabel ?? "")
                }
                .buttonStyle(PillButtonStyle(kind: choice == order ? .primary : .secondary))
                .accessibilityAddTraits(choice == order ? .isSelected : [])
            }
        }
        .padding(.horizontal, Theme.Spacing.gutter)
        .focusSection()
    }

    @ViewBuilder
    private var films: some View {
        if let story, story.state != .loaded {
            if case .failed(let message) = story.state {
                StateView(kind: .error(message) { Task { await story.load() } }).frame(height: 360)
            } else {
                ShelfSkeleton()
            }
        } else {
            ShelfRow(order == .story ? "Dans l'\((story?.timeline.storyLabel ?? "").lowercased())" : "Dans l'ordre de sortie",
                     items: Array(entries.enumerated()), id: \.element.id) { index, entry in
                SagaMovieCard(number: index + 1, entry: entry, focus: $focusedFilm)
            }
            .id(order) // a new order starts the row at its first title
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

/// A title of the saga: the poster holds the focus, its number, title and year sit below it.
private struct SagaMovieCard: View {
    let number: Int
    let entry: SagaEntry
    let focus: FocusState<String?>.Binding
    private var movie: MediaItem { entry.item }
    private var isFocused: Bool { focus.wrappedValue == entry.id }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            if entry.opensTitle {
                Group {
                    if let season = entry.season {
                        NavigationLink(value: SagaSeasonRoute(item: movie, season: season)) { PosterCard(item: movie) }
                    } else {
                        NavigationLink(value: movie) { PosterCard(item: movie) }
                    }
                }
                .buttonStyle(CardFocusStyle())
                .focused(focus, equals: entry.id)
            } else {
                // A game: shown in its place in the story, nothing to open, so the focus passes over it.
                PosterCard(item: movie)
                    .overlay { Image(systemName: "gamecontroller.fill").font(.system(size: 56)).foregroundStyle(Theme.Palette.textSecondary) }
            }

            HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.s) {
                Text("\(number)")
                    .font(Theme.Typography.rowTitle.monospacedDigit())
                    .foregroundStyle(Theme.Palette.textTertiary)
                VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                    Text(movie.name)
                        .font(Theme.Typography.cardTitle)
                        .foregroundStyle(isFocused ? Theme.Palette.textPrimary : Theme.Palette.textSecondary)
                        .lineLimit(2)
                    let caption = [entry.kind, movie.releaseInfo, entry.importance].compactMap { $0 }.filter { !$0.isEmpty }
                        .joined(separator: " · ")
                    if !caption.isEmpty {
                        Text(caption)
                            .font(Theme.Typography.caption)
                            .lineLimit(2)
                            .foregroundStyle(Theme.Palette.textTertiary)
                    }
                }
            }
            // Same height under every poster: the row aligns its cards by their bottom edge.
            .frame(width: Theme.Card.posterSize.width, height: 150, alignment: .topLeading)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(number) : \(movie.name)\(entry.kind.map { ", \($0)" } ?? "")")
    }
}

/// A saga card that stands for one season of a series: its page opens on that season.
struct SagaSeasonRoute: Hashable {
    let item: MediaItem
    let season: Int
}
