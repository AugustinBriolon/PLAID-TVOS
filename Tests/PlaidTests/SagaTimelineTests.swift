import Testing
@testable import Plaid

struct SagaTimelineTests {
    @Test func everyUniverseIsWellFormed() {
        var collections = Set<Int>()
        for timeline in SagaTimeline.all {
            #expect(timeline.entries.count >= 2, "\(timeline.key) has nothing to order")
            #expect(!timeline.source.isEmpty && !timeline.storyLabel.isEmpty)
            let keys = timeline.entries.map { "\($0.type)|\($0.tmdbID ?? 0)|\($0.season ?? 0)|\($0.game?.slug ?? "")" }
            #expect(Set(keys).count == keys.count, "\(timeline.key) lists a title twice")
            #expect(timeline.entries.allSatisfy { $0.released.count == 10 }, "\(timeline.key) has an undated title")
            for id in timeline.collections {
                #expect(collections.insert(id).inserted, "collection \(id) opens two universes")
            }
        }
    }

    /// The two orders are the same titles: a bug once showed 6 Avengers films in one and 68 Marvel titles in the other.
    @Test func bothOrdersHoldTheSameTitles() {
        for timeline in SagaTimeline.all {
            #expect(timeline.releaseOrder.count == timeline.entries.count)
            #expect(Set(timeline.releaseOrder) == Set(timeline.entries), "\(timeline.key)")
            #expect(timeline.releaseOrder.map(\.released) == timeline.releaseOrder.map(\.released).sorted())
        }
    }

    @Test func universesHaveTheirOwnNameAndOneMiddleEarth() {
        #expect(SagaTimeline.forCollection(119) == SagaTimeline.forCollection(121938))
        #expect(SagaTimeline.forCollection(119)?.title == "La Terre du Milieu")
        #expect(SagaTimeline.forCollection(86311)?.title == "Univers Marvel")
        #expect(SagaTimeline.forCollection(726871) == nil) // Dune: same order, no universe
        #expect(!SagaCollection.curatedCollectionIDs.contains(121938)) // one Middle-earth card, not two
        let avengers = SagaCollection(id: "collection:86311", tmdbCollectionID: 86311, name: "Avengers - Saga", overview: nil,
                                      posterPath: nil, backdropPath: nil, partsCount: 0)
        #expect(avengers.displayName == "Univers Marvel")
        let matrix = SagaTimeline.forCollection(2344)
        #expect(matrix?.storyLabel == "Ordre conseillé")
        #expect(matrix?.entries.first?.importance == .essential)
        #expect(matrix?.entries.contains { $0.game != nil } == true)
        #expect(SagaTimeline.forCollection(10)?.advice?.contains("ordre de sortie") == true)
    }

    /// The card announced TMDB's collection count (« 3 films » for The Lord of the Rings) while the page listed the
    /// whole universe: the card, the page header and the list now count the same titles.
    @Test func cardCountsWhatThePageLists() {
        let threeFilms = (1...3).map { MediaItem(id: "tmdb:\($0)", name: "F", type: .movie, releaseInfo: "200\($0)") }
        for timeline in SagaTimeline.all {
            for id in timeline.collections {
                let saga = SagaCollection(id: "collection:\(id)", tmdbCollectionID: id, name: "S", overview: nil, posterPath: nil,
                                          backdropPath: nil, partsCount: threeFilms.count, parts: threeFilms)
                #expect(saga.titleCountLabel == timeline.countLabel(), "\(timeline.key)")
                #expect(saga.titleCountLabel.hasPrefix("\(timeline.entries.count) "), "\(timeline.key)")
            }
            // The page header counts every entry before loading, then the titles actually listed.
            #expect(SagaTimelineViewModel.summary(of: timeline, listed: nil)?.hasPrefix(timeline.countLabel() + " · ") == true)
            #expect(SagaTimelineViewModel.summary(of: timeline, listed: 2)?.hasPrefix(timeline.countLabel(listed: 2) + " · ") == true)
        }
        #expect(SagaTimeline.forCollection(119)?.countLabel().hasSuffix(" titres") == true) // a series among the films
        #expect(SagaTimeline.forCollection(10)?.countLabel() == "12 films")
        // A plain collection: its films, loaded or not.
        let dune = SagaCollection(id: "collection:726871", tmdbCollectionID: 726871, name: "Dune Collection", overview: nil,
                                  posterPath: nil, backdropPath: nil, partsCount: 3, parts: threeFilms)
        #expect(dune.titleCountLabel == "3 films")
        let unloaded = SagaCollection(id: "collection:1", tmdbCollectionID: 1, name: "X", overview: nil, posterPath: nil,
                                      backdropPath: nil, partsCount: 1)
        #expect(unloaded.titleCountLabel == "1 film")
        #expect(SagaTimeline.countLabel(0, allFilms: false) == "0 titre")
    }

    @Test func assemblesSeasonsGamesAndMissingTitles() {
        let entries: [SagaTimeline.Entry] = [
            .title(7, .series, form: .series, season: 1, released: "2021-06-09"),
            .title(1, .movie, form: .film, released: "2019-01-01", importance: .essential),
            .game("g", name: "Jeu", released: "2003-05-15", overview: "o", importance: .storyBonus),
            .title(7, .series, form: .series, season: 2, released: "2023-10-05"),
            .title(3, .movie, form: .short, released: "2003-02-04"),
        ]
        let fetched: [MediaType: [MediaItem]] = [
            .movie: [MediaItem(id: "tmdb:1", name: "A", type: .movie, releaseInfo: "2019")],
            .series: [MediaItem(id: "tmdb:7", name: "S", type: .series, releaseInfo: "2021")],
        ]
        let result = SagaTimelineViewModel.assemble(entries, fetched: fetched)
        // The short was not returned by TMDB: left out, the rest keeps its order.
        #expect(result.map(\.item.name) == ["S", "A", "Jeu", "S"])
        #expect(result.map(\.kind) == ["Série · Saison 1", "Film", "Jeu vidéo", "Série · Saison 2"])
        #expect(result[3].item.releaseInfo == "2023") // a season shows its own year
        #expect(result[2].opensTitle == false)
        #expect(result[1].caption(number: 2) == "2 · Film · 2019 · Indispensable")
        #expect(Set(result.map(\.id)).count == 4)
        // Each season card opens its own season; a film carries none.
        #expect(result.map(\.season) == [1, nil, nil, 2])
    }
}
