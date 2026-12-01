import Foundation
import Testing
@testable import Plaid

struct AddonSubtitleTests {
    private let french = AddonSubtitle(url: "https://subs/fr.srt", lang: "fre")
    private let english = AddonSubtitle(url: "https://subs/en.srt", lang: "eng")
    private let englishAudio = MediaTrack(id: 1, name: "E-AC3 5.1 - [English]")
    private let frenchAudio = MediaTrack(id: 1, name: "AC3 - [French]")

    @Test func aFrenchFileIsAddedWhenTheFilmHasNoFrenchSubtitles() {
        let pick = TrackSelector.externalSubtitle([english, french], embedded: [MediaTrack(id: 3, name: "English - [English]")],
                                                  audio: englishAudio, mode: .auto, language: "fr", audioLanguage: "fr")
        #expect(pick == french)
    }

    @Test func nothingIsAddedWhenNotWanted() {
        let embeddedFrench = [MediaTrack(id: 3, name: "Français - [French]")]
        #expect(TrackSelector.externalSubtitle([french], embedded: embeddedFrench, audio: englishAudio,
                                               mode: .auto, language: "fr", audioLanguage: "fr") == nil)
        #expect(TrackSelector.externalSubtitle([french], embedded: [], audio: englishAudio,
                                               mode: .off, language: "fr", audioLanguage: "fr") == nil)
        // French audio in « Automatique »: only forced subtitles would be wanted, an addon file is a full one.
        #expect(TrackSelector.externalSubtitle([french], embedded: [], audio: frenchAudio,
                                               mode: .auto, language: "fr", audioLanguage: "fr") == nil)
        #expect(TrackSelector.externalSubtitle([french], embedded: [], audio: frenchAudio,
                                               mode: .alwaysOn, language: "fr", audioLanguage: "fr") == french)
        #expect(TrackSelector.externalSubtitle([AddonSubtitle(url: "file:///x.srt", lang: "fre")], embedded: [], audio: englishAudio,
                                               mode: .alwaysOn, language: "fr", audioLanguage: "fr") == nil)
    }

    @Test func languageCodesAndExtras() {
        #expect(french.isLanguage("fr") && AddonSubtitle(url: "", lang: "fr").isLanguage("fr") && !english.isLanguage("fr"))
        #expect(AddonSubtitle.extra(filename: "Film 2014.mkv", videoSize: 123) == "videoSize=123&filename=Film%202014.mkv")
        #expect(AddonSubtitle.extra(filename: nil, videoSize: nil) == nil)
    }
}
