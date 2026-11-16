import XCTest
@testable import Plaid

@MainActor
final class PersonDetailTests: XCTestCase {

    func testPersonCreditProperties() {
        let credit = PersonCredit(
            id: "tmdb:454",
            tmdbID: 454,
            title: "Inception",
            type: .movie,
            character: "Dom Cobb",
            releaseDate: "2010-07-16",
            posterPath: "/poster.jpg",
            backdropPath: "/backdrop.jpg",
            voteAverage: 8.8,
            popularity: 85.5
        )

        XCTAssertEqual(credit.releaseYear, "2010")
        XCTAssertEqual(credit.posterURL?.absoluteString, "https://image.tmdb.org/t/p/w500/poster.jpg")

        let media = credit.toMediaItem()
        XCTAssertEqual(media.id, "tmdb:454")
        XCTAssertEqual(media.name, "Inception")
        XCTAssertEqual(media.type, .movie)
        XCTAssertEqual(media.releaseInfo, "2010")
        XCTAssertEqual(media.description, "Rôle : Dom Cobb")
        XCTAssertEqual(media.imdbRating, "8.8")
    }

    func testPortraitKeepsThePhotoThePageOpenedWith() async {
        let detail = PersonDetail(id: "1", name: "A", profilePath: "/p.jpg")
        let opened = CastMember(id: "1", name: "A", photo: "https://image.tmdb.org/t/p/w276_and_h350_face/p.jpg")
        let withPhoto = PersonDetailViewModel(member: opened, service: MockPersonService(personDetail: detail))
        await withPhoto.loadIfNeeded()
        XCTAssertEqual(withPhoto.photoURL, opened.photoURL)

        let withoutPhoto = PersonDetailViewModel(member: CastMember(id: "1", name: "A"), service: MockPersonService(personDetail: detail))
        await withoutPhoto.loadIfNeeded()
        XCTAssertEqual(withoutPhoto.photoURL, detail.photoURL)
    }

    func testBirthdayIsWrittenOutInFrench() {
        XCTAssertEqual(PersonDetailViewModel.longDate("1970-09-01"), "1 septembre 1970")
        XCTAssertEqual(PersonDetailViewModel.longDate("1974-11-11"), "11 novembre 1974")
        XCTAssertNil(PersonDetailViewModel.longDate("1970"))
        XCTAssertNil(PersonDetailViewModel.longDate(""))
    }

    func testDirectorJobsAreLabelledAndOtherCrewIsIgnored() {
        XCTAssertEqual(TMDBService.directorLabel(job: "Director"), "Réalisation")
        XCTAssertEqual(TMDBService.directorLabel(job: "Creator"), "Création")
        XCTAssertNil(TMDBService.directorLabel(job: "Producer"))
        XCTAssertNil(TMDBService.directorLabel(job: nil))
    }

    func testPersonDetailViewModelFiltering() async {
        let member = CastMember(id: "6193", name: "Leonardo DiCaprio")
        let movieCredit = PersonCredit(
            id: "tmdb:1",
            tmdbID: 1,
            title: "Titanic",
            type: .movie,
            character: "Jack Dawson",
            releaseDate: "1997-12-19",
            popularity: 90.0
        )
        let seriesCredit = PersonCredit(
            id: "tmdb:2",
            tmdbID: 2,
            title: "Growing Pains",
            type: .series,
            character: "Luke Brower",
            releaseDate: "1985-09-24",
            popularity: 20.0
        )

        let mockPerson = PersonDetail(
            id: "6193",
            name: "Leonardo DiCaprio",
            biography: "Acteur américain.",
            birthday: "1974-11-11",
            placeOfBirth: "Los Angeles",
            credits: [movieCredit, seriesCredit]
        )

        let mockService = MockPersonService(personDetail: mockPerson)
        let vm = PersonDetailViewModel(member: member, service: mockService)

        XCTAssertEqual(vm.state, .idle)
        await vm.loadIfNeeded()

        XCTAssertEqual(vm.state, .loaded)
        XCTAssertEqual(vm.totalCount, 2)
        XCTAssertEqual(vm.movieCount, 1)
        XCTAssertEqual(vm.seriesCount, 1)

        // Filter: All
        vm.selectedFilter = .all
        XCTAssertEqual(vm.filteredCredits.count, 2)

        // Filter: Movies
        vm.selectedFilter = .movies
        XCTAssertEqual(vm.filteredCredits.count, 1)
        XCTAssertEqual(vm.filteredCredits.first?.title, "Titanic")

        // Filter: Series
        vm.selectedFilter = .series
        XCTAssertEqual(vm.filteredCredits.count, 1)
        XCTAssertEqual(vm.filteredCredits.first?.title, "Growing Pains")
    }

    func testPersonDetailViewModelInvalidID() async {
        let invalidMember = CastMember(id: "invalid-id", name: "Unknown")
        let vm = PersonDetailViewModel(member: invalidMember, service: MockPersonService(personDetail: nil))

        await vm.loadIfNeeded()
        XCTAssertTrue(vm.state.isFailure)
    }
}

private struct MockPersonService: MediaProviding {
    let personDetail: PersonDetail?

    func fetchCatalog(type: MediaType, genre: String?) async throws -> [MediaItem] { [] }
    func searchCatalog(type: MediaType, query: String) async throws -> [MediaItem] { [] }
    func fetchDetails(type: MediaType, id: String) async throws -> MediaDetail {
        fatalError("Not needed")
    }
    func fetchStreams(type: MediaType, id: String, extensionBaseURLs: [String]) async -> [StreamItem] { [] }
    func fetchPerson(personID: Int, language: String) async -> PersonDetail? {
        personDetail
    }
}
