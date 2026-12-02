import SwiftUI

// The Apple TV home's discovery rows (Top 10, platforms and studios, sagas, awarded titles), sized for touch.

/// "Top 10 aujourd'hui": each poster carries its rank, as on the Apple TV.
struct MobileTop10Shelf: View {
    let title: String
    let items: [MediaItem]
    @ScaledMetric(relativeTo: .largeTitle) private var rankSize: CGFloat = 76

    var body: some View {
        if !items.isEmpty {
            MobileShelfFrame(title: title) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    PosterLink(item: item, context: title) {
                        HStack(alignment: .bottom, spacing: -Theme.Spacing.s) {
                            Text("\(index + 1)")
                                .font(.system(size: rankSize, weight: .black, design: .rounded))
                                .foregroundStyle(Theme.Palette.textTertiary)
                                .accessibilityHidden(true)
                            MobilePoster(item: item)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Numéro \(index + 1) : \(item.name)")
                    }
                }
            }
        }
    }
}

/// Streaming platforms, studios or networks: each opens its catalog.
struct MobileHubShelf: View {
    let title: String
    let hubs: [BrandHub]

    var body: some View {
        if !hubs.isEmpty {
            MobileShelfFrame(title: title) {
                ForEach(hubs) { hub in
                    NavigationLink(value: hub) { MobileHubCard(hub: hub) }
                        .buttonStyle(.plain)
                }
            }
        }
    }
}

/// Same design as the Apple TV's `BrandHubCard` (ADR 0042), sized for touch.
struct MobileHubCard: View {
    let hub: BrandHub
    @ScaledMetric(relativeTo: .caption) private var iconSide: CGFloat = 76

    var body: some View {
        if hub.category == .platform {
            VStack(spacing: Theme.Spacing.xxs) {
                BrandLogo(hub: hub, maxPixel: 240)
                    .frame(width: iconSide, height: iconSide)
                    .background(Theme.Palette.surface)
                    .clipShape(RoundedRectangle(cornerRadius: iconSide * 0.235, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: iconSide * 0.235, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
                    }
                Text(hub.name)
                    .font(.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
                    .lineLimit(1)
            }
            .frame(width: iconSide + Theme.Spacing.s)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(hub.name)
        } else {
            BrandLogo(hub: hub, maxPixel: 400)
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
                .frame(width: 150, height: 84)
                .background(Theme.Palette.brandTile, in: RoundedRectangle(cornerRadius: Theme.Radius.button, style: .continuous))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(hub.name)
        }
    }
}

struct MobileSagaShelf: View {
    let title: String
    let sagas: [SagaCollection]

    var body: some View {
        if !sagas.isEmpty {
            MobileShelfFrame(title: title) {
                ForEach(sagas) { saga in
                    NavigationLink(value: saga) {
                        RemoteImage(url: saga.backdropURL ?? saga.posterURL, maxPixel: 800)
                            .frame(width: 220, height: 124)
                            .overlay(alignment: .bottomLeading) {
                                Text(saga.displayName)
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(Theme.Palette.textPrimary)
                                    .lineLimit(2)
                                    .padding(Theme.Spacing.s)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .top, endPoint: .bottom))
                            }
                            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.badge))
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(saga.displayName)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

/// Awarded films or series: the poster, a trophy, and the ceremony it won.
struct MobileAwardedShelf: View {
    let title: String
    let entries: [AwardedMediaEntry]

    var body: some View {
        if !entries.isEmpty {
            MobileShelfFrame(title: title) {
                ForEach(entries) { entry in
                    PosterLink(item: entry.item, context: title) {
                        VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                            MobilePoster(item: entry.item)
                                .overlay(alignment: .topTrailing) {
                                    Image(systemName: "trophy.fill")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(Theme.Palette.canvas)
                                        .padding(6)
                                        .background(Theme.Palette.rating, in: Circle())
                                        .padding(6)
                                        .accessibilityHidden(true)
                                }
                            Text("\(entry.primaryDistinction.shortCeremonyLabel) \(String(entry.primaryDistinction.year))")
                                .font(.caption)
                                .foregroundStyle(Theme.Palette.textSecondary)
                                .lineLimit(1)
                        }
                    }
                }
            }
        }
    }
}

/// A titled horizontal row, the frame every shelf shares.
struct MobileShelfFrame<Accessory: View, Content: View>: View {
    let title: String
    /// The trailing end of the title line, such as « Voir tout ».
    @ViewBuilder let accessory: () -> Accessory
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(Theme.Palette.textPrimary)
                Spacer(minLength: Theme.Spacing.s)
                accessory()
            }
            .padding(.horizontal, Theme.Spacing.m)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: Theme.Spacing.s) { content() }
                    .padding(.horizontal, Theme.Spacing.m)
            }
        }
    }
}

// MARK: - Pages

/// A platform's, studio's or network's catalog, loaded page by page as the grid scrolls.
struct MobileHubCatalogView: View {
    @State private var model: HubCatalogViewModel
    @Environment(\.horizontalSizeClass) private var sizeClass

    init(hub: BrandHub) {
        _model = State(initialValue: HubCatalogViewModel(hub: hub))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                Text(model.hub.subtitle)
                    .font(.subheadline)
                    .foregroundStyle(Theme.Palette.textSecondary)
                    .padding(.horizontal, Theme.Spacing.m)
                EvenColumnGrid(minimum: sizeClass == .regular ? 140 : 104) {
                    ForEach(Array(model.items.enumerated()), id: \.element.id) { index, item in
                        PosterLink(item: item, context: "hub-\(model.hub.id)") {
                            RemoteImage(url: item.posterURL, maxPixel: Theme.Card.posterPixel)
                                .aspectRatio(2 / 3, contentMode: .fit)
                                .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.badge))
                                .accessibilityLabel(item.name)
                        }
                        .onAppear {
                            if index >= model.items.count - 6 { Task { await model.loadMore() } }
                        }
                    }
                }
                .padding(.horizontal, Theme.Spacing.m)
                if model.isLoadingMore { ProgressView().frame(maxWidth: .infinity) }
            }
            .padding(.vertical, Theme.Spacing.m)
        }
        .overlay {
            if model.state == .loaded, model.items.isEmpty {
                ContentUnavailableView("Aucun titre", systemImage: "film", description: Text("Aucun contenu disponible pour le moment."))
            } else {
                MobileLoadOverlay(state: model.state) { Task { await model.loadInitial() } }
            }
        }
        .background(Theme.Palette.canvas)
        .navigationTitle(model.hub.name)
        .navigationBarTitleDisplayMode(.large)
        .task { await model.loadInitial() }
    }
}

/// A saga: its artwork with the title on it, its overview, then its films in release order (ADR 0043), or in the
/// order of the story when the saga has one (ADR 0044).
struct MobileSagaView: View {
    @State private var saga: SagaCollection
    @State private var state: LoadState = .idle
    @State private var order: SagaOrder = .release
    /// Set for a saga seen as a universe: its titles in both orders replace the collection's films.
    @State private var story: SagaTimelineViewModel?
    @State private var pageSize: CGSize = .zero
    private let service: MediaProviding

    init(saga: SagaCollection, service: MediaProviding = MediaService()) {
        _saga = State(initialValue: saga)
        _story = State(initialValue: SagaTimeline.forCollection(saga.tmdbCollectionID).map { SagaTimelineViewModel(timeline: $0, service: service) })
        self.service = service
    }

    private var entries: [SagaEntry] {
        story?.entries(order) ?? saga.parts.map { SagaEntry(item: $0, kind: nil, importance: nil, opensTitle: true) }
    }

    private var summaryLine: String {
        let count = saga.parts.isEmpty ? saga.partsCount : saga.parts.count
        return ["\(count) film\(count > 1 ? "s" : "")", saga.yearSpan].compactMap { $0 }.joined(separator: " · ")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                hero
                if let overview = story?.timeline.overview ?? saga.overview, !overview.isEmpty {
                    Text(overview)
                        .font(.callout)
                        .foregroundStyle(Theme.Palette.textSecondary)
                        .padding(.horizontal, Theme.Spacing.m)
                }
                if !saga.parts.isEmpty {
                    VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                        if story != nil {
                            Picker("Ordre", selection: $order) {
                                Text("Ordre de sortie").tag(SagaOrder.release)
                                Text(story?.timeline.storyLabel ?? "").tag(SagaOrder.story)
                            }
                            .pickerStyle(.segmented)
                            if let advice = story?.timeline.advice {
                                Label(advice, systemImage: "lightbulb")
                                    .font(.footnote)
                                    .foregroundStyle(Theme.Palette.textSecondary)
                            }
                        } else {
                            Text("Dans l'ordre de sortie")
                                .font(.headline)
                                .foregroundStyle(Theme.Palette.textPrimary)
                                .accessibilityAddTraits(.isHeader)
                        }
                        if let story, story.state != .loaded {
                            MobileLoadOverlay(state: story.state).frame(maxWidth: .infinity, minHeight: 200)
                        } else {
                            ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                                if entry.opensTitle {
                                    PosterLink(item: entry.item, context: "saga-\(saga.id)-\(order == .story ? "story" : "release")", season: entry.season) {
                                        MobileSagaFilmRow(number: index + 1, entry: entry)
                                    }
                                } else {
                                    MobileSagaFilmRow(number: index + 1, entry: entry)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, Theme.Spacing.m)
                }
            }
            .padding(.bottom, Theme.Spacing.xl)
        }
        .ignoresSafeArea(edges: .top)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { pageSize = $0 }
        .overlay { MobileLoadOverlay(state: state) { Task { await load() } } }
        .background(Theme.Palette.canvas)
        // Named for the back button of the pages it opens; shown on the artwork, not in the bar.
        .navigationTitle(saga.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1) } }
        .toolbarBackground(.hidden, for: .navigationBar)
        .modifier(ClearTopEdge())
        .task { await load() }
        .task { await story?.load() }
    }

    /// 4:3, but never more than 60 % of the screen's height: on an iPad in landscape a 4:3 artwork was taller than
    /// the screen and pushed every title below the fold.
    private var heroHeight: CGFloat? {
        pageSize == .zero ? nil : min(pageSize.width * 3 / 4, pageSize.height * 0.6)
    }

    @ViewBuilder
    private var heroFrame: some View {
        if let heroHeight {
            Color.clear.frame(maxWidth: .infinity).frame(height: heroHeight)
        } else {
            Color.clear.aspectRatio(4 / 3, contentMode: .fit).frame(maxWidth: .infinity)
        }
    }

    private var hero: some View {
        // A clear box sets the frame; the artwork fills it without widening the page.
        heroFrame
            .overlay { RemoteImage(url: saga.backdropURL ?? saga.posterURL, maxPixel: 1400) }
            .clipped()
            .overlay { LinearGradient(colors: [.clear, .clear, Theme.Palette.canvas], startPoint: .top, endPoint: .bottom) }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                    Text(saga.displayName)
                        .font(.largeTitle.weight(.bold))
                        .foregroundStyle(Theme.Palette.textPrimary)
                        .lineLimit(2)
                    Text(story?.summary ?? summaryLine)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.Palette.textSecondary)
                }
                .padding(.horizontal, Theme.Spacing.m)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
            }
    }

    private func load() async {
        guard saga.parts.isEmpty else { return state = .loaded }
        state = .loading
        if let full = await service.fetchCollection(collectionID: saga.tmdbCollectionID, language: AppPreferences.shared.metadataLanguage) {
            saga = full
            state = .loaded
        } else {
            state = .failed("Impossible de charger les films de la saga.")
        }
    }
}

private struct MobileSagaFilmRow: View {
    let number: Int
    let entry: SagaEntry
    private var film: MediaItem { entry.item }
    @ScaledMetric(relativeTo: .headline) private var posterWidth: CGFloat = 76

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Spacing.m) {
            RemoteImage(url: film.posterURL, maxPixel: Theme.Card.posterPixel,
                        placeholderSymbol: entry.opensTitle ? "film" : "gamecontroller.fill")
                .frame(width: posterWidth, height: posterWidth * 1.5)
                .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.badge))
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text(entry.caption(number: number))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.Palette.textTertiary)
                Text(film.name)
                    .font(.headline)
                    .foregroundStyle(Theme.Palette.textPrimary)
                    .multilineTextAlignment(.leading)
                if let overview = film.description, !overview.isEmpty {
                    Text(overview)
                        .font(.footnote)
                        .foregroundStyle(Theme.Palette.textSecondary)
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                }
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(number) : \(film.name), \(entry.kind ?? "film")\(entry.importance.map { ", \($0)" } ?? "")")
    }
}

/// iOS 26 blurs the top of a scroll view under the bar; on artwork that reads as a smudge.
private struct ClearTopEdge: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.scrollEdgeEffectHidden(true, for: .top)
        } else {
            content
        }
    }
}

extension MobileShelfFrame where Accessory == EmptyView {
    init(title: String, @ViewBuilder content: @escaping () -> Content) {
        self.init(title: title, accessory: { EmptyView() }, content: content)
    }
}

/// « Voir tout » in a row's header: the row's own page (ADR 0072).
struct SeeAllLink<Value: Hashable>: View {
    let value: Value

    var body: some View {
        NavigationLink(value: value) {
            Text("Voir tout").font(.subheadline.weight(.semibold))
        }
        .accessibilityHint("Ouvre tous les résultats de cette rangée")
    }
}
