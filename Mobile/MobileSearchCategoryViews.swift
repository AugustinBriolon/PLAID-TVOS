import SwiftUI

/// « Voir tout » of a search's people: every person TMDB finds, page by page as the list scrolls (ADR 0072).
struct MobilePeopleSearchView: View {
    @State private var model: PeopleSearchViewModel

    init(query: String) {
        _model = State(initialValue: PeopleSearchViewModel(query: query))
    }

    var body: some View {
        List {
            ForEach(Array(model.people.enumerated()), id: \.element.id) { index, person in
                PersonLink(member: person.member, context: "search-all", diameter: 48) {
                    RemoteImage(url: person.member.photoURL, maxPixel: 200, placeholderSymbol: "person.fill")
                        .frame(width: 48, height: 48)
                        .clipShape(Circle())
                } caption: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(person.member.name).font(.body.weight(.semibold)).foregroundStyle(Theme.Palette.textPrimary)
                        if let role = person.role {
                            Text(role).font(.caption).foregroundStyle(Theme.Palette.textSecondary)
                        }
                    }
                }
                .onAppear { if index >= model.people.count - 6 { Task { await model.loadMore() } } }
            }
        }
        .listStyle(.plain)
        .overlay {
            if case .failed(let message) = model.state {
                ContentUnavailableView("Aucun résultat", systemImage: "person.slash", description: Text(message))
            } else if model.state == .loading {
                ProgressView()
            }
        }
        .navigationTitle("Personnes")
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.loadInitial() }
    }
}

/// « Voir tout » of a search's studios: all those TMDB found, each opening its catalog (ADR 0072).
struct MobileStudiosSearchView: View {
    let route: StudiosSearchRoute

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: Theme.Spacing.s)], spacing: Theme.Spacing.m) {
                ForEach(route.studios) { hub in
                    NavigationLink(value: hub) { MobileHubCard(hub: hub) }.buttonStyle(.plain)
                }
            }
            .padding(Theme.Spacing.m)
        }
        .navigationTitle("Studios")
        .navigationBarTitleDisplayMode(.inline)
    }
}
