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
            .navigationDestination(for: PeopleSearchRoute.self) { PeopleSearchView(query: $0.query) }
            .navigationDestination(for: StudiosSearchRoute.self) { StudiosSearchView(route: $0) }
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
                    ForEach(model.sections, id: \.self) { row($0) }
                    if model.results.correctedQuery != nil { asTyped }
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
    private func correction(_ corrected: String) -> some View {
        (Text("Résultats pour ") + Text("« \(corrected) »").fontWeight(.bold))
            .font(Theme.Typography.body)
            .foregroundStyle(Theme.Palette.textPrimary)
            .padding(.horizontal, Theme.Spacing.gutter)
    }

    /// The way back to the typed text, after the rows: placed above them, it took the first « down » from the keyboard.
    private var asTyped: some View {
        Button("Rechercher « \(model.trimmedQuery) » tel quel") { model.searchAsTyped() }
            .buttonStyle(ChipButtonStyle(isSelected: false))
            .padding(.horizontal, Theme.Spacing.gutter)
            .focusSection()
    }

    /// One row per kind of result (ADR 0072), each ending on « Voir tout ».
    @ViewBuilder
    private func row(_ section: SearchSection) -> some View {
        switch section {
        case .movies:
            titles("Films", model.movies, seeAll: model.seeAll(.movie))
        case .series:
            titles("Séries", model.series, seeAll: model.seeAll(.series))
        case .spotlight:
            if let spotlight = model.results.spotlight {
                if let person = spotlight.person {
                    titles(spotlight.title, spotlight.works, seeAll: person)
                } else if let studio = spotlight.studio {
                    titles("Films \(spotlight.title)", spotlight.works, seeAll: studio)
                }
            }
        case .people:
            ShelfRow("Personnes", items: model.results.people) { person in
                NavigationLink(value: person.member) {
                    CastCard(member: CastMember(id: person.member.id, name: person.member.name, character: person.role, photo: person.member.photo))
                }
                .buttonStyle(PlainFocusStyle())
            }
            .trailingTile { SeeAllTile(value: PeopleSearchRoute(query: model.answeredQuery), size: SeeAllTile<PeopleSearchRoute>.personSize) }
        case .studios:
            ShelfRow("Studios", items: Array(model.results.studios.prefix(10))) { hub in
                NavigationLink(value: hub) { BrandHubCard(hub: hub) }
                    .buttonStyle(CardFocusStyle(showsRing: true))
            }
            .trailingTile {
                SeeAllTile(value: StudiosSearchRoute(query: model.answeredQuery, studios: model.results.studios),
                           size: Theme.Card.brandHubSize)
            }
        }
    }

    private func titles(_ title: String, _ items: [MediaItem], seeAll: some Hashable) -> some View {
        ShelfRow(title, items: items) { item in
            NavigationLink(value: item) { PosterCard(item: item) }
                .buttonStyle(CardFocusStyle())
        }
        .trailingTile { SeeAllTile(value: seeAll) }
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
