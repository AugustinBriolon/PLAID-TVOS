import Foundation
import Testing
@testable import Plaid

@MainActor
struct AppPreferencesTests {
    @Test func defaultValuesAreCorrect() {
        let defaults = UserDefaults(suiteName: "tests.preferences.\(UUID().uuidString)")!
        let prefs = AppPreferences(defaults: defaults)

        #expect(prefs.metadataLanguage == "fr")
        #expect(prefs.preferredAudioLanguage == "fr")
        #expect(prefs.subtitleMode == .auto)
        #expect(prefs.preferredSubtitleLanguage == "fr")
        #expect(prefs.showWatchProviders == true)
        #expect(prefs.effectiveTMDBKey == AppPreferences.tmdbApiKey)
        #expect(prefs.airPlayVideo, "AirPlay video is on until the viewer turns it off")
        #expect(prefs.upNextCountdown == 10)
    }

    @Test func airPlayVideoIsKeptOffOnceTurnedOff() {
        let suite = "tests.preferences.\(UUID().uuidString)"
        AppPreferences(defaults: UserDefaults(suiteName: suite)!).airPlayVideo = false
        #expect(!AppPreferences(defaults: UserDefaults(suiteName: suite)!).airPlayVideo)
    }

    @Test func persistenceSavesAcrossInstances() {
        let suite = "tests.preferences.\(UUID().uuidString)"
        let defaults1 = UserDefaults(suiteName: suite)!
        let prefs1 = AppPreferences(defaults: defaults1)

        prefs1.metadataLanguage = "es"
        prefs1.preferredAudioLanguage = "en"
        prefs1.subtitleMode = .alwaysOn
        prefs1.preferredSubtitleLanguage = "es"
        prefs1.showWatchProviders = false

        let defaults2 = UserDefaults(suiteName: suite)!
        let prefs2 = AppPreferences(defaults: defaults2)

        #expect(prefs2.metadataLanguage == "es")
        #expect(prefs2.preferredAudioLanguage == "en")
        #expect(prefs2.subtitleMode == .alwaysOn)
        #expect(prefs2.preferredSubtitleLanguage == "es")
        #expect(prefs2.showWatchProviders == false)
    }

    @Test func tmdbLanguageCodeFormatting() {
        #expect(TMDBService.tmdbLanguageCode("fr") == "fr-FR")
        #expect(TMDBService.tmdbLanguageCode("en") == "en-US")
        #expect(TMDBService.tmdbLanguageCode("es") == "es-ES")
        #expect(TMDBService.tmdbLanguageCode("de") == "de-DE")
        #expect(TMDBService.tmdbLanguageCode("it") == "it-IT")
        #expect(TMDBService.tmdbLanguageCode("ja") == "ja-JP")
        #expect(TMDBService.tmdbLanguageCode("pt-BR") == "pt-BR")
    }

    @Test func supportedLanguageHelper() {
        #expect(SupportedLanguage.name(for: "fr") == "Français")
        #expect(SupportedLanguage.name(for: "en").contains("English"))
        #expect(SupportedLanguage.name(for: "unknown") == "UNKNOWN")
    }
}

@MainActor
struct SpoilerPreferenceTests {
    private func progress(_ position: Double, of duration: Double) -> PlaybackProgress {
        PlaybackProgress(item: MediaItem(id: "tt1", name: "S", type: .series), video: nil, position: position, duration: duration, updatedAt: .now)
    }

    @Test func onlyEpisodesNotStartedAreHidden() {
        let preferences = AppPreferences(defaults: UserDefaults(suiteName: "tests.spoilers.\(UUID().uuidString)")!)
        #expect(!preferences.hidesSpoiler(progress: nil), "off by default")
        preferences.hideSpoilers = true
        #expect(preferences.hidesSpoiler(progress: nil))
        #expect(!preferences.hidesSpoiler(progress: progress(120, of: 1400)))
        #expect(!preferences.hidesSpoiler(progress: progress(1400, of: 1400)))
    }

    @Test func seenTitlesAreDimmedUnlessTurnedOff() {
        let defaults = UserDefaults(suiteName: "tests.dimSeen.\(UUID().uuidString)")!
        #expect(AppPreferences(defaults: defaults).dimSeenTitles, "on by default")
        AppPreferences(defaults: defaults).dimSeenTitles = false
        #expect(!AppPreferences(defaults: defaults).dimSeenTitles, "the choice is kept")
    }
}
