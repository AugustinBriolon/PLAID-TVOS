import SwiftUI

struct SearchView: View {
    @State private var model = SearchViewModel()
    @Binding var path: NavigationPath
    /// Reports whether the root screen is showing (no title page pushed).
    @Binding var atRoot: Bool

    init(path: Binding<NavigationPath> = .constant(NavigationPath()), atRoot: Binding<Bool> = .constant(true)) {
        _path = path
        _atRoot = atRoot
    }

    var body: some View {
        NavigationStack(path: $path) {
            ZStack {
                Theme.Palette.canvas.ignoresSafeArea()
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
                        results
                            .transition(.opacity)
                    }
                    .padding(.vertical, Theme.Spacing.l)
                    .animation(Theme.Motion.fade, value: model.state)
                }
                .scrollIndicators(.hidden)
            }
            .opensRailOnExit(when: path.isEmpty)
            .searchable(text: $model.query, prompt: "Films, séries, acteurs, studios…")
            .navigationDestination(for: MediaItem.self) { DetailView(item: $0) }
            .navigationDestination(for: CastMember.self) { PersonDetailView(member: $0) }
            .navigationDestination(for: BrandHub.self) { HubCatalogView(hub: $0) }
        }
        .task {
            #if DEBUG
            // `-plaidDebugSearch "<query>"`: opens on that search, for the focus audit (typing with the remote is slow).
            if model.query.isEmpty, let preset = UserDefaults.standard.string(forKey: "plaidDebugSearch") { model.query = preset }
            #endif
            await model.loadSuggestions()
        }
        .onChange(of: path.count) { _, count in atRoot = count == 0 }
        // A search asked through Siri: back to the results root, with the spoken term (VoiceSearch).
        .onChange(of: VoiceSearch.shared.term, initial: true) { _, term in
            guard let term else { return }
            path.removeLast(path.count)
            model.query = term
            VoiceSearch.shared.term = nil
        }
    }

    @ViewBuilder
    private var results: some View {
        if model.trimmedQuery.isEmpty {
            if !model.suggestions.isEmpty { PosterGrid(title: "Recherches populaires", items: model.suggestions) }
        } else {
            switch model.state {
            case .loading where !model.hasResults, .idle:
                StateView(kind: .loading("Recherche de « \(model.trimmedQuery) »…")).frame(height: 400)
            case .failed(let message):
                StateView(kind: .error(message) { model.retry() }).frame(height: 500)
            default:
                if model.hasResults {
                    if let corrected = model.results.correctedQuery { correction(corrected) }
                    filterPills
                    found
                } else {
                    StateView(kind: .empty(
                        symbol: "magnifyingglass",
                        title: "Aucun résultat pour « \(model.trimmedQuery) »",
                        message: "Vérifiez l'orthographe ou essayez un autre titre."
                    ))
                    .frame(height: 500)
                }
            }
        }
    }

    /// A misspelt query was searched as the name it most likely meant (ADR 0069): said in plain text, out of the focus path.
    /// The way back to the typed text is a chip at the end of the filter row (« Rechercher « spiederman » »).
    private func correction(_ corrected: String) -> some View {
        (Text("Résultats pour ") + Text("« \(corrected) »").fontWeight(.bold))
            .font(Theme.Typography.body)
            .foregroundStyle(Theme.Palette.textPrimary)
            .padding(.horizontal, Theme.Spacing.gutter)
    }

    /// Tout · Films · Séries · Personnes, the chosen one filled (ADR 0046).
    private var filterPills: some View {
        HStack(spacing: Theme.Spacing.m) {
            ForEach(SearchFilter.allCases) { choice in
                Button(choice.rawValue) { model.filter = choice }
                    .buttonStyle(PillButtonStyle(kind: choice == model.filter ? .primary : .secondary))
                    .accessibilityAddTraits(choice == model.filter ? .isSelected : [])
            }
            if model.results.correctedQuery != nil {
                Button("Rechercher « \(model.trimmedQuery) »") { model.searchAsTyped() }
                    .buttonStyle(ChipButtonStyle(isSelected: false))
            }
        }
        .padding(.horizontal, Theme.Spacing.gutter)
        .focusSection()
    }

    /// The person or studio the query names first, then the titles, then the people and studios it matched.
    @ViewBuilder
    private var found: some View {
        if let spotlight = model.results.spotlight, !model.shownSpotlightWorks.isEmpty {
            if let studio = spotlight.studio {
                ShelfRow(spotlight.title, items: [studio]) { hub in
                    NavigationLink(value: hub) { BrandHubCard(hub: hub) }
                        .buttonStyle(CardFocusStyle(showsRing: true))
                }
            }
            PosterGrid(title: spotlight.studio == nil ? spotlight.title : "Films \(spotlight.title)", items: model.shownSpotlightWorks)
        }
        if !model.shownTitles.isEmpty {
            PosterGrid(title: model.shownSpotlightWorks.isEmpty ? model.filter == .all ? "Films et séries" : model.filter.rawValue : "Autres résultats",
                       items: model.shownTitles)
        }
        // People show only when asked for: a query that names someone already brings their works.
        if model.filter == .people, !model.results.people.isEmpty {
            ShelfRow("Personnes", items: model.results.people) { person in
                NavigationLink(value: person.member) {
                    CastCard(member: CastMember(id: person.member.id, name: person.member.name, character: person.role, photo: person.member.photo))
                }
                .buttonStyle(PlainFocusStyle())
            }
        }
        if model.filter == .all, model.results.spotlight?.studio == nil, !model.results.studios.isEmpty {
            ShelfRow("Studios", items: model.results.studios) { hub in
                NavigationLink(value: hub) { BrandHubCard(hub: hub) }
                    .buttonStyle(CardFocusStyle(showsRing: true))
            }
        }
    }
}

/// Wrapping grid of posters with a title, shared by Search.
struct PosterGrid: View {
    let title: String?
    let items: [MediaItem]
    /// Called when a poster gains focus (pages use it to follow the focused title).
    var onFocus: ((MediaItem?) -> Void)?

    private let columns = [GridItem(.adaptive(minimum: Theme.Card.posterSize.width), spacing: Theme.Spacing.cardGap)]

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            if let title {
                Text(title).font(Theme.Typography.rowTitle)
            }
            LazyVGrid(columns: columns, alignment: .leading, spacing: Theme.Spacing.xl) {
                ForEach(items) { item in
                    NavigationLink(value: item) { PosterCard(item: item) }
                        .buttonStyle(CardFocusStyle(onFocus: { onFocus?(item) }))
                }
            }
        }
        .padding(.horizontal, Theme.Spacing.gutter)
        .focusSection()
    }
}
