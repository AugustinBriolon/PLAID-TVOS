import SwiftUI

struct MyListView: View {
    @Environment(LibraryStore.self) private var library
    @Environment(\.railOpener) private var opener
    /// Hidden pages are kept alive but disabled (RootView): only the shown one may move the focus.
    @Environment(\.isEnabled) private var isShown
    @State private var backdrop = BackdropModel()
    @State private var calendar = ReleaseCalendarModel()
    @Environment(ProfileStore.self) private var profiles
    @State private var showsCalendar = false
    /// What « Rechercher dans Ma liste » holds: the grid shows only the titles it names.
    @State private var filterText = ""
    @FocusState private var focusedItemID: String?
    @State private var lastFocusedItemID: String?
    @State private var pendingNeighborID: String?
    @State private var focusRestoreTarget: String?
    @State private var focusRestoreTask: Task<Void, Never>?
    @Binding var path: NavigationPath

    private let columns = [GridItem(.adaptive(minimum: Theme.Card.posterSize.width), spacing: Theme.Spacing.cardGap)]

    init(path: Binding<NavigationPath> = .constant(NavigationPath())) {
        _path = path
    }

    var body: some View {
        NavigationStack(path: $path) {
            ZStack {
                DynamicBackdrop(model: backdrop, fallback: library.myList.first)
                list
            }
            .opensRailOnExit(when: path.isEmpty)
            .navigationDestination(for: MediaItem.self) { DetailView(item: $0) }
            .navigationDestination(for: EpisodeRoute.self) { DetailView(item: $0.item, season: $0.season, episode: $0.episode) }
            .navigationDestination(for: CastMember.self) { PersonDetailView(member: $0) }
        }
        .fullScreenCover(isPresented: $showsCalendar) {
            ReleaseCalendarView(entries: calendar.entries) { entry in
                showsCalendar = false
                open(entry)
            }
        }
        // An empty list has nothing to focus: opened first (or emptied elsewhere), the page left the remote dead until
        // Menu. The rail takes the focus instead (focus audit, 2026-11-27).
        .task(id: [library.myList.isEmpty, isShown]) {
            guard library.myList.isEmpty, isShown, path.isEmpty else { return }
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled, focusedItemID == nil else { return }
            opener.open()
        }
        .task(id: followedTitles.map(\.id)) { await calendar.load(items: followedTitles, profileID: profiles.activeID) }
        #if DEBUG
        .onChange(of: calendar.entries.isEmpty) { _, empty in
            if !empty, UserDefaults.standard.bool(forKey: "plaidDebugCalendar") { showsCalendar = true }
        }
        #endif
        .onChange(of: focusedItemID) { _, newValue in
            if let newValue {
                lastFocusedItemID = newValue
            }
        }
        .onChange(of: library.myList.map(\.id)) { oldIDs, newIDs in
            guard let targetSource = lastFocusedItemID,
                  oldIDs.contains(targetSource),
                  !newIDs.contains(targetSource) else { return }
            let neighbor = FocusNeighbor.nearestRemaining(oldIDs: oldIDs, newIDs: newIDs, removedID: targetSource)
            if path.isEmpty {
                if let neighbor {
                    restoreFocusAfterRemoval(neighbor)
                } else {
                    openRailAfterEmptyRemoval()
                }
            } else {
                pendingNeighborID = neighbor
            }
        }
        .onChange(of: path.count) { _, count in
            guard count == 0 else { return }
            if let neighbor = pendingNeighborID {
                pendingNeighborID = nil
                restoreFocusAfterRemoval(neighbor)
            } else if library.myList.isEmpty, lastFocusedItemID != nil {
                lastFocusedItemID = nil
                openRailAfterEmptyRemoval()
            }
        }
    }

    /// The page's title row is always here, empty list or not: the calendar must stay reachable with nothing to show.
    @ViewBuilder
    private var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Group {
                if library.myList.isEmpty {
                    StateView(kind: .empty(
                        symbol: AppTab.myList.symbol,
                        title: "Votre liste est vide",
                        message: "Ajoutez des films et des séries avec le bouton « Ma liste » pour les retrouver ici."
                    ))
                } else {
                    ScrollView(.vertical) {
                        VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                            if !upcomingEpisodes.isEmpty, filterText.isEmpty {
                                ShelfRow("Prochains épisodes", items: upcomingEpisodes) { entry in
                                    Button { open(entry) } label: { UpcomingEpisodeCard(entry: entry) }
                                        .buttonStyle(CardFocusStyle(onFocus: { backdrop.focus(entry.title) }))
                                }
                            }
                            if shownItems.isEmpty { noMatch }
                            LazyVGrid(columns: columns, alignment: .leading, spacing: Theme.Spacing.xl) {
                                ForEach(shownItems) { item in
                                    NavigationLink(value: item) { PosterCard(item: item) }
                                        .buttonStyle(CardFocusStyle(onFocus: {
                                            backdrop.focus(item)
                                            lastFocusedItemID = item.id
                                            if focusRestoreTarget == item.id {
                                                focusRestoreTarget = nil
                                                focusRestoreTask?.cancel()
                                            }
                                        }))
                                        .focused($focusedItemID, equals: item.id)
                                        .contextMenu {
                                            Button("Retirer de Ma liste", systemImage: "xmark.circle", role: .destructive) {
                                                removeFromMyList(item)
                                            }
                                        }
                                }
                            }
                            .padding(.horizontal, Theme.Spacing.gutter)
                            .focusSection()
                        }
                        .padding(.vertical, Theme.Spacing.l)
                    }
                    .scrollIndicators(.hidden)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// « Ma liste » and the calendar at its far right. A full-width focus section: « up » from any card reaches the icon.
    private var header: some View {
        HStack(alignment: .center) {
            Text("Ma liste")
                .font(Theme.Typography.pageTitle).tracking(Theme.Typography.displayTracking)
            Spacer(minLength: Theme.Spacing.l)
            CalendarButton { showsCalendar = true }
            searchField
        }
        .padding(.horizontal, Theme.Spacing.gutter)
        .padding(.top, Theme.Spacing.l)
        .focusSection()
    }

    /// An episode opens its series on that episode (its season selected, its card focused); a film opens its page.
    private func open(_ entry: CalendarEntry) {
        if case .episode(let season, let number, _) = entry.kind {
            path.append(EpisodeRoute(item: entry.title, season: season, episode: number))
        } else {
            path.append(entry.title)
        }
    }

    /// The list as the search leaves it (ADR 0069).
    private var shownItems: [MediaItem] { LibraryFilter.matching(library.myList, query: filterText) }

    /// Right of « Calendrier », in the same capsule: clicking opens Apple's keyboard, « Terminé » keeps the filter.
    private var searchField: some View {
        // A wide gap: the focused field grows 6 % (14 pt each side) and must not cover the button beside it.
        HStack(spacing: Theme.Spacing.l) {
            HeaderSearchField(text: $filterText, prompt: "Rechercher dans Ma liste")
            if !filterText.isEmpty {
                Button { filterText = "" } label: { Image(systemName: "xmark").headerControl(square: true) }
                    .buttonStyle(HeaderControlStyle())
                    .accessibilityLabel("Effacer la recherche")
            }
        }
    }

    /// Nothing in the list answers the search: say so, and offer the whole catalog (the Search tab, with the text).
    private var noMatch: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            Text("Aucun titre de Ma liste pour « \(filterText.trimmingCharacters(in: .whitespaces)) »")
                .font(Theme.Typography.rowTitle)
            Button("Chercher dans tout le catalogue") { VoiceSearch.shared.term = filterText }
                .buttonStyle(ChipButtonStyle(isSelected: false))
        }
        .padding(.horizontal, Theme.Spacing.gutter)
        .focusSection()
    }

    /// Everything in Ma liste, and the series in progress: what the calendar follows.
    private var followedTitles: [MediaItem] {
        var inProgress = library.continueWatching(type: .series).map(\.item)
        #if DEBUG
        // Store-screenshot automation: `-plaidDebugFollow tmdb:81723,tmdb:1399` follows more series.
        for id in (UserDefaults.standard.string(forKey: "plaidDebugFollow") ?? "").split(separator: ",") {
            inProgress.insert(MediaItem(id: String(id), name: "", type: .series), at: 0)
        }
        #endif
        return ReleaseCalendarModel.followed(myList: library.myList, inProgress: inProgress)
    }

    private var upcomingEpisodes: [CalendarEntry] {
        calendar.upcoming(today: ReleaseCalendar.day(of: Date()))
    }

    private func removeFromMyList(_ item: MediaItem) {
        let neighbor = FocusNeighbor.nearestRemainingID(in: library.myList.map(\.id), removing: item.id)
        lastFocusedItemID = nil
        pendingNeighborID = nil
        library.toggleMyList(item)
        if let neighbor {
            restoreFocusAfterRemoval(neighbor)
        } else {
            openRailAfterEmptyRemoval()
        }
    }

    private func restoreFocusAfterRemoval(_ targetID: String) {
        focusRestoreTarget = targetID
        FocusRestorer.schedule(
            target: targetID,
            focus: $focusedItemID,
            currentTask: &focusRestoreTask,
            isStillPending: { focusRestoreTarget == targetID },
            onExhausted: { if focusRestoreTarget == targetID { focusRestoreTarget = nil } }
        )
    }

    private func openRailAfterEmptyRemoval() {
        focusRestoreTask?.cancel()
        focusRestoreTarget = nil
        focusRestoreTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(320))
            guard !Task.isCancelled, library.myList.isEmpty else { return }
            opener.open()
        }
    }
}
