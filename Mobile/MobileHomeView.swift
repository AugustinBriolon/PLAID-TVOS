import SwiftUI

/// Touch home: the Apple TV app's rows (`HomeViewModel`), sized for a phone or a tablet.
struct MobileHomeView: View {
    @State private var model = HomeViewModel(scope: nil)

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Theme.Spacing.l) {
                    if let billboard = model.billboard {
                        NavigationLink(value: billboard) { MobileBillboard(item: billboard) }
                            .buttonStyle(.plain)
                    }
                    MobileShelf(title: model.top10Title, items: model.top10)
                    MobileShelf(title: "Actuellement au cinéma", items: model.nowPlaying)
                    MobileShelf(title: "Tendances de la semaine", items: model.trendingWeek)
                    ForEach(model.shelves) { MobileShelf(title: $0.title, items: $0.items) }
                }
                .padding(.bottom, Theme.Spacing.xl)
            }
            .overlay { MobileLoadOverlay(state: model.state) }
            .background(Theme.Palette.canvas)
            .ignoresSafeArea(edges: .top)
            .navigationDestination(for: MediaItem.self) { MobileDetailView(item: $0) }
            .task { await model.loadIfNeeded() }
        }
    }
}

private struct MobileBillboard: View {
    let item: MediaItem

    var body: some View {
        // A phone is held upright: the poster fills it, a 16:9 backdrop would be cropped to a sliver.
        RemoteImage(url: item.posterURL ?? item.backgroundURL, maxPixel: 1600)
            .frame(maxWidth: .infinity)
            .frame(height: 520)
            .clipped()
            .overlay(alignment: .bottomLeading) {
                Text(item.name)
                    .font(.largeTitle.weight(.black))
                    .foregroundStyle(Theme.Palette.textPrimary)
                    .padding(Theme.Spacing.m)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(LinearGradient(colors: [.clear, Theme.Palette.canvas], startPoint: .top, endPoint: .bottom))
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(item.name)
    }
}

struct MobileShelf: View {
    let title: String
    let items: [MediaItem]

    var body: some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(Theme.Palette.textPrimary)
                    .padding(.horizontal, Theme.Spacing.m)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: Theme.Spacing.s) {
                        ForEach(items) { item in
                            NavigationLink(value: item) { MobilePoster(item: item) }
                                .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, Theme.Spacing.m)
                }
            }
        }
    }
}

struct MobilePoster: View {
    let item: MediaItem

    var body: some View {
        RemoteImage(url: item.posterURL, maxPixel: 400)
            .frame(width: 112, height: 168)
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.badge))
            .accessibilityLabel(item.name)
    }
}

/// Spinner while the first load runs, the error text if it failed.
struct MobileLoadOverlay: View {
    let state: LoadState

    var body: some View {
        switch state {
        case .idle, .loading: ProgressView()
        case .failed(let message):
            ContentUnavailableView("Chargement impossible", systemImage: "wifi.exclamationmark", description: Text(message))
        case .loaded: EmptyView()
        }
    }
}
