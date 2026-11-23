import SwiftUI

/// Bottom tab bar: the Apple TV rail's browsing destinations (`AppTab`), each with its own navigation stack.
struct MobileRootView: View {
    @Environment(PlaybackCoordinator.self) private var playback
    @Environment(AuthService.self) private var auth
    @Environment(ProfileStore.self) private var profiles
    @Environment(LibraryStore.self) private var library
    @Environment(ExtensionStore.self) private var extensions
    @Environment(CloudSyncEngine.self) private var syncEngine

    @State private var showsProfiles = false

    var body: some View {
        @Bindable var playback = playback
        TabView {
            tab(.home) { MobileHomeView(scope: nil) }
            tab(.movies) { MobileHomeView(scope: .movie) }
            tab(.series) { MobileHomeView(scope: .series) }
            tab(.myList) { MobileMyListView() }
            tab(.search) { MobileSearchView() }
        }
        .overlay {
            if playback.isResolving {
                ProgressView("Recherche d’une source…")
                    .padding(Theme.Spacing.l)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
            }
        }
        .fullScreenCover(isPresented: Binding(
            get: { playback.session != nil },
            set: { if !$0 { playback.close() } }
        )) {
            MobilePlayerView()
        }
        // First launch, signed out: the sign-in page, which "Plus tard" dismisses for good (as on the Apple TV).
        .fullScreenCover(isPresented: Binding(get: { auth.showsWelcome }, set: { if !$0 { auth.dismissWelcome() } })) {
            MobileSignInView(dismissTitle: "Plus tard") { auth.dismissWelcome() }
        }
        .fullScreenCover(isPresented: $showsProfiles) {
            MobileProfilesView {
                showsProfiles = false
            }
        }
        #if DEBUG
        .onAppear {
            // A bare link played at launch (`PLAID_DEBUG_PLAY_URL`), like `-plaidDebugPlayURL` on the Apple TV.
            guard var link = ProcessInfo.processInfo.environment["PLAID_DEBUG_PLAY_URL"] else { return }
            // `documents:name.mp4`: a file copied into the app's Documents folder (`devicectl device copy to`).
            if link.hasPrefix("documents:"), let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
                link = documents.appendingPathComponent(String(link.dropFirst("documents:".count))).absoluteString
            }
            auth.dismissWelcome()
            let item = MediaItem(id: PlaybackCoordinator.testLinkItemID, name: "Film de test", type: .movie)
            Task { await playback.play(item: item, preferred: StreamItem(name: "Test", url: link)) }
        }
        #endif
        .alert("Lecture impossible", isPresented: Binding(
            get: { playback.errorMessage != nil },
            set: { if !$0 { playback.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(playback.errorMessage ?? "")
        }
        // Each profile has its own list and progress: follow the active one.
        .onChange(of: profiles.activeID) { _, id in
            library.switchProfile(to: id)
            extensions.switchProfile(to: id)
            syncEngine.triggerPushDebounced()
        }
        .onChange(of: profiles.profiles) {
            syncEngine.triggerPushDebounced()
        }
        .onChange(of: library.syncRevision) {
            syncEngine.triggerPushDebounced()
        }
        .onChange(of: auth.isAuthenticated) { _, signedIn in
            if !signedIn { playback.close() }
        }
        // The account's profiles replaced this device's first-launch profile, or sign-in asked who is watching.
        .onChange(of: profiles.adoptionCount) {
            showsProfiles = true
        }
    }

    private func tab(_ destination: AppTab, @ViewBuilder content: @escaping () -> some View) -> some TabContent<Never> {
        Tab(destination.title, systemImage: destination.symbol) { MobileStack(content: content) }
    }
}

/// A poster opened from a given place: the source id lets the title page zoom out of that very poster.
struct PosterRoute: Hashable {
    let item: MediaItem
    let sourceID: String
}

extension EnvironmentValues {
    @Entry var posterNamespace: Namespace.ID?
}

/// Navigation stack whose title and person pages grow out of the tapped poster or portrait.
struct MobileStack<Content: View>: View {
    @ViewBuilder let content: () -> Content
    @Namespace private var posters

    var body: some View {
        NavigationStack {
            content()
                .background(Theme.Palette.canvas)
                .navigationDestination(for: PosterRoute.self) { route in
                    MobileDetailView(item: route.item)
                        .navigationTransition(.zoom(sourceID: route.sourceID, in: posters))
                }
                .navigationDestination(for: PersonRoute.self) { route in
                    MobilePersonView(member: route.member)
                        .navigationTransition(.zoom(sourceID: route.sourceID, in: posters))
                }
        }
        .environment(\.posterNamespace, posters)
    }
}

/// A poster that opens its title page. `context` tells apart the same title shown in two rows.
struct PosterLink<Label: View>: View {
    let item: MediaItem
    let context: String
    @ViewBuilder let label: () -> Label
    @Environment(\.posterNamespace) private var posters

    private var sourceID: String { "\(context)|\(item.id)" }

    var body: some View {
        NavigationLink(value: PosterRoute(item: item, sourceID: sourceID)) {
            if let posters {
                label().matchedTransitionSource(id: sourceID, in: posters)
            } else {
                label()
            }
        }
        .buttonStyle(.plain)
    }
}

/// Posters in a grid that adapts from a phone to a tablet.
struct MobilePosterGrid: View {
    let items: [MediaItem]
    let context: String
    @Environment(\.horizontalSizeClass) private var sizeClass

    private var minimum: CGFloat { sizeClass == .regular ? 140 : 104 }

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: minimum), spacing: Theme.Spacing.s)], spacing: Theme.Spacing.s) {
            ForEach(items) { item in
                PosterLink(item: item, context: context) {
                    RemoteImage(url: item.posterURL, maxPixel: Theme.Card.posterPixel)
                        .aspectRatio(2 / 3, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.badge))
                        .accessibilityLabel(item.name)
                }
            }
        }
        .padding(.horizontal, Theme.Spacing.m)
    }
}

struct MobileMyListView: View {
    @Environment(LibraryStore.self) private var library

    var body: some View {
        ScrollView { MobilePosterGrid(items: library.myList, context: "myList") }
            .overlay {
                if library.myList.isEmpty {
                    ContentUnavailableView(
                        "Votre liste est vide", systemImage: AppTab.myList.symbol,
                        description: Text("Ajoutez des films et des séries avec le bouton « Ma liste » pour les retrouver ici.")
                    )
                }
            }
            .navigationTitle(AppTab.myList.title)
    }
}

struct MobileSearchView: View {
    @State private var model = SearchViewModel()

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Theme.Spacing.l) {
                if model.trimmedQuery.isEmpty {
                    section("Suggestions", model.suggestions)
                } else {
                    section("Films", model.movies)
                    section("Séries", model.series)
                }
            }
        }
        .overlay {
            if !model.trimmedQuery.isEmpty, model.state == .loaded, !model.hasResults {
                ContentUnavailableView.search(text: model.trimmedQuery)
            }
        }
        .searchable(text: $model.query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Films, séries")
        .navigationTitle(AppTab.search.title)
        .task { await model.loadSuggestions() }
    }

    @ViewBuilder
    private func section(_ title: String, _ items: [MediaItem]) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text(title).font(.headline).padding(.horizontal, Theme.Spacing.m)
                MobilePosterGrid(items: items, context: "search-\(title)")
            }
        }
    }
}
