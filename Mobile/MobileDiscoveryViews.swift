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
struct MobileShelfFrame<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text(title)
                .font(.headline)
                .foregroundStyle(Theme.Palette.textPrimary)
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
                LazyVGrid(columns: [GridItem(.adaptive(minimum: sizeClass == .regular ? 140 : 104), spacing: Theme.Spacing.s)], spacing: Theme.Spacing.s) {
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
                MobileLoadOverlay(state: model.state)
            }
        }
        .background(Theme.Palette.canvas)
        .navigationTitle(model.hub.name)
        .navigationBarTitleDisplayMode(.large)
        .task { await model.loadInitial() }
    }
}

/// A saga: its overview, then its films numbered in release order.
struct MobileSagaView: View {
    @State private var saga: SagaCollection
    @State private var state: LoadState = .idle
    @Environment(\.horizontalSizeClass) private var sizeClass
    private let service: MediaProviding

    init(saga: SagaCollection, service: MediaProviding = MediaService()) {
        _saga = State(initialValue: saga)
        self.service = service
    }

    private var accent: Color { saga.accentColorHex.map { Color(hex: $0) } ?? Theme.Palette.textPrimary }

    private var summaryLine: String {
        let count = saga.parts.isEmpty ? saga.partsCount : saga.parts.count
        return ["\(count) film\(count > 1 ? "s" : "")", saga.yearSpan].compactMap { $0 }.joined(separator: " · ")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    Capsule().fill(accent).frame(width: 48, height: 4).accessibilityHidden(true)
                    Text(summaryLine).font(.subheadline).foregroundStyle(Theme.Palette.textSecondary)
                    if let overview = saga.overview, !overview.isEmpty {
                        Text(overview).font(.callout).foregroundStyle(Theme.Palette.textPrimary)
                    }
                }
                .padding(.horizontal, Theme.Spacing.m)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: sizeClass == .regular ? 140 : 104), spacing: Theme.Spacing.s, alignment: .top)], spacing: Theme.Spacing.m) {
                    ForEach(Array(saga.parts.enumerated()), id: \.element.id) { index, film in
                        PosterLink(item: film, context: "saga-\(saga.id)") {
                            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                                RemoteImage(url: film.posterURL, maxPixel: Theme.Card.posterPixel)
                                    .aspectRatio(2 / 3, contentMode: .fit)
                                    .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.badge))
                                Text("\(index + 1) · \(film.name)")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Theme.Palette.textPrimary)
                                    .lineLimit(2)
                            }
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("Film \(index + 1) : \(film.name)")
                        }
                    }
                }
                .padding(.horizontal, Theme.Spacing.m)
            }
            .padding(.vertical, Theme.Spacing.m)
        }
        .overlay { MobileLoadOverlay(state: state) }
        .background(Theme.Palette.canvas)
        .navigationTitle(saga.displayName)
        .navigationBarTitleDisplayMode(.large)
        .task { await load() }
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
