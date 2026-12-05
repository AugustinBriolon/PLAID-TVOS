import Foundation
import Testing
@testable import Plaid

struct SourceFiltersTests {
    private func row(_ description: String) -> SourcePresentation {
        let stream = StreamItem(name: "X", description: description, url: "https://a.example/\(description)")
        return SourcePresentation(stream: stream, release: stream.release)
    }

    private var rows: [SourcePresentation] {
        [row("Film.2024.2160p.HEVC.TrueHD.Atmos.7.1.MULTi.FRENCH"), row("Film.2024.1080p.x264.DDP5.1"),
         row("Film.2024.1080p.x265.AAC2.0.FRENCH")]
    }

    @Test func qualitySoundAndFrenchNarrowTheList() {
        #expect(SourceFilters(quality: .fullHD).apply(to: rows).shown.count == 2)
        #expect(SourceFilters(sound: .atmos).apply(to: rows).shown.count == 1)
        #expect(SourceFilters(sound: .surround).apply(to: rows).shown.count == 2)
        #expect(SourceFilters(sound: .stereo).apply(to: rows).shown.count == 1)
        #expect(SourceFilters(frenchOnly: true).apply(to: rows).shown.count == 2)
    }

    @Test func aTargetHidesWhatItCannotShowAndSaysHowMany() {
        var profile = CastDeviceProfile.forModel("Chromecast")
        profile.learn(refused: CastMedia(codec: .hevc, height: 2160))
        let chambre = CastDeviceMemory.Device(id: "a1", name: "Chambre", model: "Chromecast", profile: profile)
        let filters = SourceFilters(target: chambre)
        let (shown, hidden) = filters.apply(to: rows)
        #expect(shown.map { filters.verdict(for: $0) } == [.plays])
        #expect(hidden == 2)
        var all = filters
        all.showsIncompatible = true
        #expect(all.apply(to: rows).shown.count == 3)
    }
}
