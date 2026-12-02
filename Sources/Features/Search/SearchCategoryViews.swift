import SwiftUI

extension SeeAllTile {
    /// The size of a person's card (`CastCard`), for the « Personnes » row.
    static var personSize: CGSize { CGSize(width: 170, height: 230) }
}

/// « Voir tout » of a search's people: every person TMDB finds, page by page as the grid scrolls (ADR 0072).
struct PeopleSearchView: View {
    @State private var model: PeopleSearchViewModel
    private let columns = [GridItem(.adaptive(minimum: 200), spacing: Theme.Spacing.cardGap)]

    init(query: String) {
        _model = State(initialValue: PeopleSearchViewModel(query: query))
    }

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
                SearchCategoryHeader(title: "Personnes", query: model.query)
                switch model.state {
                case .idle, .loading:
                    StateView(kind: .loading("Recherche des personnes…")).frame(height: 400)
                case .failed(let message):
                    StateView(kind: .error(message) { Task { await model.loadInitial() } }).frame(height: 400)
                case .loaded:
                    LazyVGrid(columns: columns, alignment: .leading, spacing: Theme.Spacing.xl) {
                        ForEach(Array(model.people.enumerated()), id: \.element.id) { index, person in
                            NavigationLink(value: person.member) {
                                CastCard(member: CastMember(id: person.member.id, name: person.member.name, character: person.role,
                                                            photo: person.member.photo))
                            }
                            .buttonStyle(PlainFocusStyle())
                            .onAppear { if index >= model.people.count - 6 { Task { await model.loadMore() } } }
                        }
                    }
                    .padding(.horizontal, Theme.Spacing.gutter)
                    .focusSection()
                }
            }
            .padding(.vertical, Theme.Spacing.xl)
        }
        .scrollIndicators(.hidden)
        .background(Theme.Palette.canvas.ignoresSafeArea())
        .task { await model.loadInitial() }
    }
}

/// « Voir tout » of a search's studios: all those TMDB found, each opening its catalog (ADR 0072).
struct StudiosSearchView: View {
    let route: StudiosSearchRoute
    private let columns = [GridItem(.adaptive(minimum: Theme.Card.brandHubSize.width), spacing: Theme.Spacing.cardGap)]

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
                SearchCategoryHeader(title: "Studios", query: route.query)
                LazyVGrid(columns: columns, alignment: .leading, spacing: Theme.Spacing.xl) {
                    ForEach(route.studios) { hub in
                        NavigationLink(value: hub) { BrandHubCard(hub: hub) }
                            .buttonStyle(CardFocusStyle(showsRing: true))
                    }
                }
                .padding(.horizontal, Theme.Spacing.gutter)
                .focusSection()
            }
            .padding(.vertical, Theme.Spacing.xl)
        }
        .scrollIndicators(.hidden)
        .background(Theme.Palette.canvas.ignoresSafeArea())
    }
}

/// The title of a « Voir tout » page: the kind of result, and the query it answers.
private struct SearchCategoryHeader: View {
    let title: String
    let query: String

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
            Text(title).font(Theme.Typography.pageTitle).tracking(Theme.Typography.displayTracking)
            Text("Résultats pour « \(query) »").font(Theme.Typography.body).foregroundStyle(Theme.Palette.textSecondary)
        }
        .padding(.horizontal, Theme.Spacing.gutter)
    }
}
