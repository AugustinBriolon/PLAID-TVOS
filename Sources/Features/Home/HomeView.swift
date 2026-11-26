import SwiftUI

/// Accueil / Films / Séries: billboard followed by personal and catalog rows.
struct HomeView: View {
    @State private var model: HomeViewModel
    @State private var forYou = ForYouViewModel()
    @Environment(LibraryStore.self) private var library
    @Environment(PlaybackCoordinator.self) private var playback
    @Environment(\.railBlocker) private var railBlocker
    /// False while another tab is shown: hidden pages are disabled.
    @Environment(\.isEnabled) private var isShown
    @FocusState private var focused: String?
    @State private var lastFocusedToken: String?
    @State private var pendingFocusToken: String?
    @State private var focusRestoreTarget: String?
    @State private var focusRestoreTask: Task<Void, Never>?
    @State private var playOrigin: String?
    @State private var backdrop = BackdropModel()
    @Namespace private var zoomNamespace
    @State private var zoomSource = ZoomSource()

    @Binding private var path: NavigationPath
    /// A title to show on top of this page (Top Shelf link); consumed once pushed.
    @Binding private var linkedTitle: MediaItem?

    init(scope: MediaType?, path: Binding<NavigationPath> = .constant(NavigationPath()), linkedTitle: Binding<MediaItem?> = .constant(nil)) {
        _model = State(initialValue: HomeViewModel(scope: scope))
        _path = path
        _linkedTitle = linkedTitle
    }

    var body: some View {
        NavigationStack(path: $path) {
            ZStack {
                DynamicBackdrop(model: backdrop, fallback: model.billboard)
                // The catalog fades in once loaded instead of replacing the spinner in one frame.
                content
                    .transition(.opacity)
                    .animation(Theme.Motion.fade, value: model.state)
            }
            .opensRailOnExit(when: path.isEmpty)
            .navigationDestination(for: MediaItem.self) {
                DetailView(item: $0).navigationTransition(.zoom(sourceID: zoomSource.id, in: zoomNamespace))
            }
            .navigationDestination(for: CastMember.self) { PersonDetailView(member: $0) }
            .navigationDestination(for: BrandHub.self) { HubCatalogView(hub: $0) }
            .navigationDestination(for: SagaCollection.self) { SagaDetailView(saga: $0) }
        }
        .restoresFocusAfterPlayback($focused, to: playOrigin)
        .task { await model.loadIfNeeded() }
        // What was watched, liked or disliked changed, or another profile took over: rank again.
        .task(id: library.tasteSignature) {
            await forYou.refresh(progress: library.allProgress, feedback: library.feedbackEntries, scope: model.scope)
        }
        .onChange(of: focused) { _, newValue in
            if let newValue {
                lastFocusedToken = newValue
            }
        }
        .onChange(of: scopedMyList.map(\.id)) { oldIDs, newIDs in
            guard let last = lastFocusedToken,
                  last.hasPrefix("mylist-") else { return }
            let removedID = String(last.dropFirst(7))
            guard oldIDs.contains(removedID), !newIDs.contains(removedID) else { return }
            let nextID = FocusNeighbor.nearestRemaining(oldIDs: oldIDs, newIDs: newIDs, removedID: removedID)
            let nextToken = nextID.map { "mylist-\($0)" } ?? (model.billboard != nil ? "billboard" : nil)
            guard let nextToken else { return }
            if path.isEmpty {
                restoreFocusSoon(nextToken)
            } else {
                pendingFocusToken = nextToken
            }
        }
        // The skeleton holds nothing focusable and the focus engine does not look again when the catalog
        // replaces it: the page then had no focus, so Menu left the app and "down" skipped the play button.
        .onChange(of: model.state) { _, state in
            guard state == .loaded, model.billboard != nil, focused == nil,
                  isShown, path.isEmpty, !railBlocker.railFocused else { return }
            restoreFocusSoon("billboard")
        }
        .modifier(HomeFailureRecovery(model: model))
        .onChange(of: path.count) { _, count in
            guard count == 0, let nextToken = pendingFocusToken else { return }
            pendingFocusToken = nil
            restoreFocusSoon(nextToken)
        }
        .onChange(of: linkedTitle, initial: true) { _, item in
            guard let item else { return }
            path = NavigationPath([item])
            linkedTitle = nil
        }
    }

    @ViewBuilder
    private var content: some View {
        if case .failed(let message) = model.state {
            StateView(kind: .error(message) { Task { await model.retry() } })
        } else {
            // One page for loading and loaded: « Reprendre la lecture » comes from the library and shows at once, as on
            // iPhone, and keeps its place (and the focus) when the catalog arrives around it.
            let isLoaded = model.state == .loaded
            ScrollView(.vertical) {
                LazyVStack(alignment: .leading, spacing: Theme.Spacing.xl) {
                    if !isLoaded {
                        BillboardSkeleton()
                    } else if let billboard = model.billboard {
                        BillboardView(
                            item: billboard,
                            playTitle: library.resumeEntry(forTitle: billboard.id) == nil ? "Lecture" : "Reprendre",
                            isInMyList: library.isInMyList(billboard.id),
                            onPlay: { play(from: "billboard") { await playback.play(item: billboard) } },
                            onToggleMyList: { library.toggleMyList(billboard) },
                            playFocus: $focused,
                            onFocus: { markFocused("billboard", backdropItem: nil) }
                        )
                    }
                    // Seen at once, focusable once loaded: focus landing on it first would leave the page scrolled past the
                    // billboard that appears above it.
                    resumeRow.disabled(!isLoaded)
                    if isLoaded {
                        contentRows
                    } else {
                        ShelfSkeleton()
                    }
                }
                .padding(.bottom, Theme.Spacing.xxl)
            }
            .scrollIndicators(.hidden)
            .ignoresSafeArea(edges: .top)
        }
    }

    @ViewBuilder
    private var resumeRow: some View {
        let resumable = library.continueWatching(type: model.scope)
        if !resumable.isEmpty {
            ShelfRow("Reprendre la lecture", items: resumable) { entry in
                Button {
                    play(from: "resume-\(entry.item.id)") { await playback.play(item: entry.item, video: entry.video) }
                } label: {
                    LandscapeCard(
                        imageURL: entry.video?.thumbnailURL ?? entry.item.backgroundURL,
                        title: entry.item.name,
                        subtitle: entry.video.map { "\($0.code) · \($0.cleanName ?? "")" },
                        progress: entry.fraction
                    )
                }
                .buttonStyle(CardFocusStyle(onFocus: { markFocused("resume-\(entry.item.id)", backdropItem: entry.item) }))
                .focused($focused, equals: "resume-\(entry.item.id)")
                // Long press on the clickpad.
                .contextMenu {
                    Button("Voir la fiche", systemImage: "info.circle") { path.append(entry.item) }
                    Button("Retirer de Reprendre la lecture", systemImage: "xmark.circle", role: .destructive) {
                        removeContinueWatching(entry, from: resumable)
                    }
                    Button(library.isInMyList(entry.item.id) ? "Retirer de Ma liste" : "Ajouter à Ma liste",
                           systemImage: library.isInMyList(entry.item.id) ? "checkmark" : "plus") {
                        library.toggleMyList(entry.item)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var contentRows: some View {
        switch model.scope {
        case .movie:
            movieContentRows
        case .series:
            seriesContentRows
        case nil:
            homeContentRows
        }
    }

    @ViewBuilder
    private var movieContentRows: some View {
        if !model.nowPlaying.isEmpty {
            posterRow("Actuellement au cinéma", items: model.nowPlaying)
        }

        personalRows

        hubRow("Plateformes de streaming", hubs: model.moviePlatforms)

        if !model.top10.isEmpty {
            top10Row
        }

        if !model.sagas.isEmpty {
            sagaRow("Sagas & Franchises", sagas: model.sagas)
        }

        hubRow("Studios de cinéma", hubs: model.movieStudios)

        if !model.awardedMovies.isEmpty {
            awardedMediaRow("Films primés", entries: model.awardedMovies)
        }

        ForEach(model.shelves) { shelf in
            posterRow(shelf.title, items: shelf.items)
        }
    }

    @ViewBuilder
    private var seriesContentRows: some View {
        hubRow("Plateformes de streaming", hubs: model.seriesPlatforms)

        if !model.top10.isEmpty {
            top10Row
        }

        hubRow("Studios & Chaînes de prestige", hubs: model.seriesNetworks)

        if !model.awardedSeries.isEmpty {
            awardedMediaRow("Séries primées", entries: model.awardedSeries)
        }

        personalRows

        ForEach(model.shelves) { shelf in
            posterRow(shelf.title, items: shelf.items)
        }
    }

    @ViewBuilder
    private var homeContentRows: some View {
        if !model.top10.isEmpty {
            top10Row
        }

        hubRow("Plateformes de streaming", hubs: model.moviePlatforms)

        if !model.nowPlaying.isEmpty {
            posterRow("Actuellement au cinéma", items: model.nowPlaying)
        }

        personalRows

        if !model.sagas.isEmpty {
            sagaRow("Sagas & Franchises", sagas: model.sagas)
        }

        if !model.awardedMovies.isEmpty {
            awardedMediaRow("Films primés", entries: model.awardedMovies)
        }

        if !model.awardedSeries.isEmpty {
            awardedMediaRow("Séries primées", entries: model.awardedSeries)
        }

        ForEach(model.shelves) { shelf in
            posterRow(shelf.title, items: shelf.items)
        }
    }

    private var top10Row: some View {
        ShelfRow(model.top10Title, items: Array(model.top10.enumerated()), id: \.element.id) { entry in
            NavigationLink(value: entry.element) {
                Top10Card(rank: entry.offset + 1, item: entry.element)
            }
            .buttonStyle(CardFocusStyle(showsSheen: false, onFocus: { backdrop.focus(entry.element) }))
        }
    }

    private func hubRow(_ title: String, hubs: [BrandHub]) -> some View {
        ShelfRow(title, items: hubs) { hub in
            VStack(spacing: Theme.Spacing.s) {
                NavigationLink(value: hub) {
                    BrandHubCard(hub: hub)
                }
                .buttonStyle(CardFocusStyle(showsRing: true, onFocus: { backdrop.focus(nil) }))
                // Outside the button: the focus ring and scale stay on the icon. A logo already names its studio.
                if hub.category == .platform {
                    Text(hub.name)
                        .font(Theme.Typography.caption)
                        .foregroundStyle(Theme.Palette.textSecondary)
                        .lineLimit(1)
                        .frame(width: Theme.Card.platformIconSide + Theme.Spacing.l)
                        .accessibilityHidden(true)
                }
            }
        }
    }

    private var scopedMyList: [MediaItem] {
        guard let scope = model.scope else { return library.myList }
        return library.myList.filter { $0.type == scope }
    }

    /// "Ma liste", then what the profile's history suggests.
    @ViewBuilder
    private var personalRows: some View {
        let myList = scopedMyList
        if !myList.isEmpty {
            myListRow(items: myList)
        }
        if !forYou.items.isEmpty {
            forYouRow
        }
    }

    /// "Pourrait vous plaire" (ADR 0031): a long press says whether the suggestion is a good one.
    private var forYouRow: some View {
        ShelfRow(ForYouViewModel.title, items: forYou.items) { item in
            let sourceID = "foryou-\(item.id)"
            NavigationLink(value: item) {
                PosterCard(item: item)
                    .matchedTransitionSource(id: sourceID, in: zoomNamespace) { source in
                        source.clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
                    }
            }
            .buttonStyle(CardFocusStyle(onFocus: {
                markFocused(sourceID, backdropItem: item)
                zoomSource.id = sourceID
            }))
            .focused($focused, equals: sourceID)
            .contextMenu { FeedbackButtons(item: item) }
        }
    }

    private func myListRow(items: [MediaItem]) -> some View {
        ShelfRow("Ma liste", items: items) { item in
            NavigationLink(value: item) { PosterCard(item: item) }
                .buttonStyle(CardFocusStyle(onFocus: { markFocused("mylist-\(item.id)", backdropItem: item) }))
                .focused($focused, equals: "mylist-\(item.id)")
                .contextMenu {
                    Button("Retirer de Ma liste", systemImage: "xmark.circle", role: .destructive) {
                        removeFromMyList(item, in: items)
                    }
                }
        }
    }

    private func markFocused(_ token: String, backdropItem: MediaItem?) {
        backdrop.focus(backdropItem)
        lastFocusedToken = token
        if focusRestoreTarget == token {
            focusRestoreTarget = nil
            focusRestoreTask?.cancel()
        }
    }

    private func removeContinueWatching(_ entry: PlaybackProgress, from resumable: [PlaybackProgress]) {
        let nextID = FocusNeighbor.nearestRemainingID(in: resumable.map(\.item.id), removing: entry.item.id)
        let targetToken = nextID.map { "resume-\($0)" } ?? (model.billboard != nil ? "billboard" : nil)
        lastFocusedToken = nil
        pendingFocusToken = nil
        library.removeFromContinueWatching(titleID: entry.item.id)
        TopShelfRefresher.refresh()
        if let targetToken {
            restoreFocusSoon(targetToken)
        }
    }

    private func removeFromMyList(_ item: MediaItem, in items: [MediaItem]) {
        let nextID = FocusNeighbor.nearestRemainingID(in: items.map(\.id), removing: item.id)
        let targetToken = nextID.map { "mylist-\($0)" } ?? (model.billboard != nil ? "billboard" : nil)
        lastFocusedToken = nil
        pendingFocusToken = nil
        library.toggleMyList(item)
        if let targetToken {
            restoreFocusSoon(targetToken)
        }
    }

    private func restoreFocusSoon(_ targetToken: String) {
        focusRestoreTarget = targetToken
        FocusRestorer.schedule(
            target: targetToken,
            focus: $focused,
            currentTask: &focusRestoreTask,
            isStillPending: { focusRestoreTarget == targetToken },
            onExhausted: { if focusRestoreTarget == targetToken { focusRestoreTarget = nil } }
        )
    }

    private func awardedMediaRow(_ title: String, entries: [AwardedMediaEntry]) -> some View {
        ShelfRow(title, items: entries) { entry in
            AwardedMediaCard(entry: entry, onFocus: { backdrop.focus(entry.item) })
        }
    }

    private func sagaRow(_ title: String, sagas: [SagaCollection]) -> some View {
        ShelfRow(title, items: sagas) { saga in
            NavigationLink(value: saga) {
                SagaCard(saga: saga)
            }
            .buttonStyle(CardFocusStyle(onFocus: { backdrop.focus(saga.backdropItem) }))
        }
    }

    private func play(from origin: String, _ start: @escaping () async -> Void) {
        playOrigin = origin
        Task { await start() }
    }

    private func posterRow(_ title: String, items: [MediaItem]) -> some View {
        ShelfRow(title, items: items) { item in
            let sourceID = "\(title)-\(item.id)"
            NavigationLink(value: item) {
                PosterCard(item: item)
                    // On the poster, inside the focus style: applied after it, the transition source clips the
                    // focus scale to the resting frame, so the picture grew inside a card that did not.
                    .matchedTransitionSource(id: sourceID, in: zoomNamespace) { source in
                        source.clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
                    }
            }
            .buttonStyle(CardFocusStyle(onFocus: {
                backdrop.focus(item)
                zoomSource.id = sourceID
            }))
        }
    }
}

/// The poster the title page zooms out of: the last focused one. The same title can sit in several
/// rows, so the row is part of the identifier. A plain reference, not observed: writing it on every
/// focus change must not re-render the page.
private final class ZoomSource {
    var id = ""
}
