import Foundation
import Testing
@testable import Plaid

@MainActor
struct PlaybackCoordinatorTests {
    let library = LibraryStore(defaults: makeDefaults(), now: TestClock().now)

    private func makeCoordinator(_ service: StubService, extensions urls: [String] = ["https://extension"]) -> PlaybackCoordinator {
        let extensions = ExtensionStore(storage: InMemorySecretStorage(urls), profileStorage: InMemorySecretStorage())
        return PlaybackCoordinator(service: service, extensions: extensions, library: library, device: .all,
                                   audioLanguage: { "fr" })
    }

    /// ADR 0084: a handed-over request reports once whether it started or what the viewer saw instead.
    @Test func aHandOverReportsWhetherItStarted() async {
        let coordinator = makeCoordinator(StubService())
        var outcomes: [String] = []
        coordinator.onCastOutcome = { id, started, message in outcomes.append("\(id) \(started) \(message ?? "-")") }
        let stream = StreamItem(name: "Ext", url: "https://ok")

        await coordinator.play(CastRequest(item: movie("tt9"), video: nil, stream: stream, position: 60, id: "c1"))
        #expect(outcomes.isEmpty) // opened, not yet playing
        coordinator.rememberSource(stream)
        coordinator.rememberSource(stream)
        #expect(outcomes == ["c1 true -"])

        // A series with no episode fails before any player opens.
        let series = MediaItem(id: "tt404", name: "S", type: .series)
        await coordinator.play(CastRequest(item: series, video: nil, stream: stream, position: 0, id: "c2"))
        #expect(outcomes.last == "c2 false Aucun épisode disponible pour cette série.")

        // Left before it started: nothing to say, the phone stops waiting by itself.
        await coordinator.play(CastRequest(item: movie("tt9"), video: nil, stream: stream, position: 0, id: "c3"))
        coordinator.close()
        coordinator.rememberSource(stream)
        #expect(outcomes.count == 2)
    }

    @Test func explainsHowToGetExtensionsWhenNoneIsActive() async {
        let coordinator = makeCoordinator(StubService(), extensions: [])
        await coordinator.play(item: movie("tt9"))
        #expect(coordinator.session == nil)
        #expect(coordinator.errorMessage?.contains("espace compte") == true)
    }

    @Test func picksBestPlayableStreamsAndResumePoint() async {
        var service = StubService()
        service.streams["tt9"] = [stream("T", "2160p", url: nil, infoHash: "h"), stream("[RD+]", "1080p", url: "https://ok")]
        library.updateProgress(item: movie("tt9"), video: nil, position: 900, duration: 6000)
        let coordinator = makeCoordinator(service)
        await coordinator.play(item: movie("tt9"))
        #expect(coordinator.session?.candidates.map(\.url) == ["https://ok"])
        #expect(coordinator.session?.resumePosition == 900)
    }

    @Test func resolvingTitleIsClearedOnceThePlayIsSettled() async {
        var service = StubService()
        service.streams["tt9"] = [stream("[RD+]", "1080p", url: "https://ok")]
        let coordinator = makeCoordinator(service)
        #expect(!coordinator.isResolving)
        await coordinator.play(item: movie("tt9"))
        #expect(coordinator.resolvingItem == nil)
        await coordinator.play(item: movie("tt404"))
        #expect(coordinator.resolvingItem == nil)
    }

    @Test func resumesOnTheSourceUsedLastTimeAndRemembersTracks() async {
        var service = StubService()
        let best = stream("[RD+] Best", "2160p", url: "https://best")
        let yesterday = stream("[RD+] Subbed", "720p", url: "https://subbed")
        service.streams["tt9"] = [best, yesterday]
        let coordinator = makeCoordinator(service)

        await coordinator.play(item: movie("tt9"))
        #expect(coordinator.session?.candidates.first?.url == "https://best")
        coordinator.rememberSource(yesterday)
        coordinator.rememberTracks(audioTitle: "Coréen")
        coordinator.rememberTracks(subtitleTitle: "Français", subtitlesOff: false)
        coordinator.close()

        await coordinator.play(item: movie("tt9"))
        #expect(coordinator.session?.candidates.map(\.url) == ["https://subbed", "https://best"])
        let choice = coordinator.rememberedChoice()
        #expect(choice?.audioTitle == "Coréen")
        #expect(choice?.subtitleTitle == "Français")
        #expect(choice?.subtitlesOff == false)
        coordinator.rememberTracks(subtitlesOff: true)
        #expect(coordinator.rememberedChoice()?.subtitleTitle == nil)
        #expect(coordinator.rememberedChoice()?.subtitlesOff == true)
        // The link itself is never stored: only the source's name.
        #expect(library.playbackChoice(for: "tt9")?.sourceKey?.contains("https") == false)
    }

    @Test func closingDuringTheSearchCancelsIt() async {
        var service = StubService()
        service.streams["tt9"] = [stream("[RD+]", "1080p", url: "https://ok")]
        service.streamDelay = .milliseconds(150)
        let coordinator = makeCoordinator(service)
        let search = Task { await coordinator.play(item: movie("tt9")) }
        try? await Task.sleep(for: .milliseconds(40))
        #expect(coordinator.isResolving)
        coordinator.close()
        #expect(!coordinator.isResolving)
        await search.value
        #expect(coordinator.session == nil)
        #expect(coordinator.errorMessage == nil)
    }

    @Test func reportsWhenNothingIsPlayable() async {
        var service = StubService()
        service.streams["tt9"] = [stream("T", url: nil, infoHash: "h")]
        let coordinator = makeCoordinator(service)
        await coordinator.play(item: movie("tt9"))
        #expect(coordinator.session == nil)
        #expect(coordinator.errorMessage != nil)
    }

    @Test func aNotReadyClipNamesTheDebridServiceAndRetryAsksAgain() async {
        var service = StubService()
        service.streams["tt9"] = [stream("[RD+]", "1080p", url: "https://clip")]
        let coordinator = makeCoordinator(service)
        var probed = false
        coordinator.probeLink = { _ in probed = true; return .reachable }
        #expect(!coordinator.canRetry)
        await coordinator.play(item: movie("tt9"))
        coordinator.playbackFailed(lastURL: URL(string: "https://clip"), notReady: true)
        try? await Task.sleep(for: .milliseconds(800))
        #expect(!probed)
        #expect(coordinator.errorMessage == PlaybackFailure.notReady.message)
        #expect(coordinator.canRetry)

        await coordinator.retryLastPlay()
        #expect(coordinator.errorMessage == nil)
        #expect(coordinator.session?.candidates.first?.url == "https://clip")
    }

    @Test func seriesResumeTheWatchedEpisodeAndQueueTheNextOne() async {
        let series = show("tt1")
        var service = StubService()
        service.details["tt1"] = MediaDetail(id: "tt1", name: "Série", type: .series, videos: [episode(1, 1), episode(1, 2)])
        service.streams["tt1:1:1"] = [stream("[RD+]", url: "https://e1")]
        service.streams["tt1:1:2"] = [stream("[RD+]", url: "https://e2")]
        library.updateProgress(item: series, video: episode(1, 1), position: 120, duration: 2400)

        let coordinator = makeCoordinator(service)
        await coordinator.play(item: series)
        #expect(coordinator.session?.video?.id == "tt1:1:1")
        #expect(coordinator.session?.nextEpisode?.id == "tt1:1:2")

        coordinator.recordProgress(position: 2300, duration: 2400)
        #expect(library.resumeEntry(forTitle: "tt1")?.video?.id == "tt1:1:2")

        await coordinator.playNextEpisode()
        #expect(coordinator.session?.candidates.first?.url == "https://e2")
    }

    /// Resuming another episode starts like the last one watched: its release group, its audio and subtitles.
    @Test func aResumedEpisodeTakesTheLastEpisodesChoice() async {
        let series = show("tt1")
        let group = StreamBehaviorHints(bingeGroup: "team-vff-1080p")
        var service = StubService()
        service.details["tt1"] = MediaDetail(id: "tt1", name: "Série", type: .series, videos: [episode(1, 1), episode(1, 2)])
        service.streams["tt1:1:1"] = [StreamItem(name: "[RD+] VFF", title: "S01E01 VFF 720p", url: "https://e1-vff", behaviorHints: group)]
        service.streams["tt1:1:2"] = [
            StreamItem(name: "[RD+] 4K", title: "S01E02 2160p", url: "https://e2-4k"),
            StreamItem(name: "[RD+] VFF", title: "S01E02 VFF 720p", url: "https://e2-vff", behaviorHints: group),
        ]
        let coordinator = makeCoordinator(service)

        await coordinator.play(item: series, video: episode(1, 1))
        coordinator.rememberSource(service.streams["tt1:1:1"]![0])
        coordinator.rememberTracks(audioTitle: "Anglais (VO)")
        coordinator.rememberTracks(subtitleTitle: "Français", subtitlesOff: false)
        coordinator.close()

        // Not « Épisode suivant »: a later resume from the title's page.
        await coordinator.play(item: series, video: episode(1, 2))
        #expect(coordinator.session?.candidates.first?.url == "https://e2-vff")
        let choice = coordinator.rememberedChoice()
        #expect(choice?.audioTitle == "Anglais (VO)")
        #expect(choice?.subtitleTitle == "Français")
        // The episode's own later choice wins over the series one.
        coordinator.rememberTracks(audioTitle: "Français")
        #expect(coordinator.rememberedChoice()?.audioTitle == "Français")
        #expect(library.playbackChoice(for: "tt1")?.sourceKey == nil)
    }

    @Test func aFilmKeepsNoSeriesChoice() async {
        var service = StubService()
        service.streams["tt9"] = [stream("[RD+]", url: "https://a")]
        let coordinator = makeCoordinator(service)
        await coordinator.play(item: movie("tt9"))
        coordinator.rememberTracks(audioTitle: "Français")
        #expect(library.playbackChoice(for: "tt9")?.audioTitle == "Français")
        #expect(coordinator.rememberedChoice()?.audioTitle == "Français")
    }

    @Test func aChoiceSavedBefore15StillDecodes() throws {
        let old = #"{"sourceKey":"a.mkv","audioTitle":"Français","updatedAt":0}"#
        let choice = try JSONDecoder().decode(PlaybackChoice.self, from: Data(old.utf8))
        #expect(choice.sourceKey == "a.mkv")
        #expect(choice.bingeGroup == nil)
    }

    @Test func preferredStreamBypassesRanking() async {
        let coordinator = makeCoordinator(StubService())
        await coordinator.play(item: movie("tt9"), preferred: stream("Manual", url: "https://manual"))
        #expect(coordinator.session?.candidates.map(\.url) == ["https://manual"])
    }
}
