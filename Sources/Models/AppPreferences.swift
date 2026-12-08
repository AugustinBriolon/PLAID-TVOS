import Foundation
import Observation

/// Mode de gestion des sous-titres au démarrage de la lecture.
public enum SubtitlePreferenceMode: String, CaseIterable, Codable, Sendable {
    /// Sous-titres complets si l'audio n'est pas dans la langue préférée ; sous-titres forcés uniquement si l'audio est dans la langue préférée.
    case auto = "auto"
    /// Active systématiquement les sous-titres dans la langue préférée.
    case alwaysOn = "alwaysOn"
    /// Aucun sous-titre activé au démarrage de la lecture.
    case off = "off"

    public var title: String {
        switch self {
        case .auto: return "Automatique"
        case .alwaysOn: return "Toujours activé"
        case .off: return "Désactivé"
        }
    }
}

/// Langues courantes supportées pour les préférences et les métadonnées.
public struct SupportedLanguage: Identifiable, Hashable, Sendable {
    public let code: String
    public let name: String

    public var id: String { code }

    public static let all: [SupportedLanguage] = [
        SupportedLanguage(code: "fr", name: "Français"),
        SupportedLanguage(code: "en", name: "English (Anglais)"),
        SupportedLanguage(code: "es", name: "Español (Espagnol)"),
        SupportedLanguage(code: "de", name: "Deutsch (Allemand)"),
        SupportedLanguage(code: "it", name: "Italiano (Italien)"),
        SupportedLanguage(code: "pt", name: "Português (Portugais)"),
        SupportedLanguage(code: "ja", name: "日本語 (Japonais)"),
    ]

    public static func name(for code: String) -> String {
        all.first(where: { $0.code == code })?.name ?? code.uppercased()
    }
}

/// Préférences de l'application (langue des métadonnées, audio, sous-titres, clés de services).
/// Persisté dans AppGroup.defaults pour être accessible dans toute l'application.
@MainActor
@Observable
public final class AppPreferences {
    public static let shared = AppPreferences()

    private enum Keys {
        static let metadataLanguage = "app.preferences.metadataLanguage"
        static let preferredAudioLanguage = "app.preferences.preferredAudioLanguage"
        static let subtitleMode = "app.preferences.subtitleMode"
        static let preferredSubtitleLanguage = "app.preferences.preferredSubtitleLanguage"
        static let tmdbApiKey = "app.preferences.tmdbApiKey"
        static let showWatchProviders = "app.preferences.showWatchProviders"
        static let subtitleSize = "app.preferences.subtitleSize"
        static let subtitleBackground = "app.preferences.subtitleBackground"
        static let airPlayVideo = "app.preferences.airPlayVideo"
        static let upNextCountdown = "app.preferences.upNextCountdown"
        static let useSystemCaptions = "app.preferences.useSystemCaptions"
        static let matchFrameRate = "app.preferences.matchFrameRate"
        static let hideSpoilers = "app.preferences.hideSpoilers"
        static let dimSeenTitles = "app.preferences.dimSeenTitles"
        static let episodeAlerts = "app.preferences.episodeAlerts"
        static let editorialAlerts = "app.preferences.editorialAlerts"
        static let movieAlerts = "app.preferences.movieAlerts"
        static let mutedReminderTitles = "app.preferences.mutedReminderTitles"
    }

    /// Clé API TMDB (v3) injectée au build via `Config/Secrets.xcconfig` → Info.plist (`TMDBApiKey`).
    public nonisolated static var tmdbApiKey: String {
        (Bundle.main.object(forInfoDictionaryKey: "TMDBApiKey") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    private let defaults: UserDefaults

    public var metadataLanguage: String {
        didSet { defaults.set(metadataLanguage, forKey: Keys.metadataLanguage) }
    }

    public var preferredAudioLanguage: String {
        didSet { defaults.set(preferredAudioLanguage, forKey: Keys.preferredAudioLanguage) }
    }

    public var subtitleMode: SubtitlePreferenceMode {
        didSet { defaults.set(subtitleMode.rawValue, forKey: Keys.subtitleMode) }
    }

    public var preferredSubtitleLanguage: String {
        didSet { defaults.set(preferredSubtitleLanguage, forKey: Keys.preferredSubtitleLanguage) }
    }

    /// Extension façade : logos « Disponible sur » (JustWatch/TMDB) sur la fiche titre.
    public var showWatchProviders: Bool {
        didSet { defaults.set(showWatchProviders, forKey: Keys.showWatchProviders) }
    }

    /// Size of text subtitles, relative to the picture.
    public var subtitleSize: SubtitleSize {
        didSet { defaults.set(subtitleSize.rawValue, forKey: Keys.subtitleSize) }
    }

    /// A dark band behind text subtitles, for bright pictures.
    public var subtitleBackground: Bool {
        didSet { defaults.set(subtitleBackground, forKey: Keys.subtitleBackground) }
    }

    /// iPhone: sends the picture, not only the sound, when the player's sound goes to an AirPlay TV (ADR 0060).
    /// On unless the viewer turned it off: checked in sync on an Apple TV 4K, an Apple TV HD and a Samsung TV.
    public var airPlayVideo: Bool {
        didSet { defaults.set(airPlayVideo, forKey: Keys.airPlayVideo) }
    }

    /// Subtitles drawn as set in the system's Accessibility settings (Sous-titres et sous-titrage) instead of
    /// Plaid's size and band.
    public var useSystemCaptions: Bool {
        didSet { defaults.set(useSystemCaptions, forKey: Keys.useSystemCaptions) }
    }

    /// Apple TV: asks the TV for the film's frame rate, when « Adapter au contenu » is on in the system settings.
    public var matchFrameRate: Bool {
        didSet { defaults.set(matchFrameRate, forKey: Keys.matchFrameRate) }
    }

    /// Blurs the picture of episodes not started yet: it often gives the plot away.
    public var hideSpoilers: Bool {
        didSet { defaults.set(hideSpoilers, forKey: Keys.hideSpoilers) }
    }

    /// Fades the posters of titles already seen in rows and grids (ADR 0080). On unless the viewer turns it off.
    public var dimSeenTitles: Bool {
        didSet { defaults.set(dimSeenTitles, forKey: Keys.dimSeenTitles) }
    }

    /// « New episode » reminders on the iPhone (ADR 0075): off until the viewer turns them on and the system allows them.
    public var episodeAlerts: Bool {
        didSet { defaults.set(episodeAlerts, forKey: Keys.episodeAlerts) }
    }

    /// Release-day reminders of the films the viewer follows (ADR 0075).
    public var movieAlerts: Bool {
        didSet { defaults.set(movieAlerts, forKey: Keys.movieAlerts) }
    }

    /// Titles the viewer silenced one by one on the Notifications page, whatever the series and films switches say.
    public var mutedReminderTitles: Set<String> {
        didSet { defaults.set(mutedReminderTitles.sorted(), forKey: Keys.mutedReminderTitles) }
    }

    /// Plaid's event notices (ADR 0076): promotional, so off until the viewer opts in on the Notifications page.
    public var editorialAlerts: Bool {
        didSet { defaults.set(editorialAlerts, forKey: Keys.editorialAlerts) }
    }

    /// Whether this episode's picture is hidden: on, and not started nor watched.
    public func hidesSpoiler(progress: PlaybackProgress?) -> Bool {
        hideSpoilers && (progress?.position ?? 0) <= 0 && progress?.isFinished != true
    }

    /// Seconds « Épisode suivant » fills before the next episode starts; 0 never starts it alone.
    public var upNextCountdown: Int {
        didSet { defaults.set(upNextCountdown, forKey: Keys.upNextCountdown) }
    }

    /// Plaid's own style; the player swaps in the system one when `useSystemCaptions` is on (Models stay
    /// Foundation-only, the system style needs MediaAccessibility).
    public var subtitleStyle: SubtitleStyle { SubtitleStyle(size: subtitleSize, hasBackground: subtitleBackground) }

    public var effectiveTMDBKey: String {
        Self.tmdbApiKey
    }

    public init(defaults: UserDefaults = AppGroup.defaults) {
        self.defaults = defaults
        self.metadataLanguage = defaults.string(forKey: Keys.metadataLanguage) ?? "fr"
        self.preferredAudioLanguage = defaults.string(forKey: Keys.preferredAudioLanguage) ?? "fr"
        if let rawMode = defaults.string(forKey: Keys.subtitleMode),
           let mode = SubtitlePreferenceMode(rawValue: rawMode) {
            self.subtitleMode = mode
        } else {
            self.subtitleMode = .auto
        }
        self.preferredSubtitleLanguage = defaults.string(forKey: Keys.preferredSubtitleLanguage) ?? "fr"
        self.subtitleSize = defaults.string(forKey: Keys.subtitleSize).flatMap(SubtitleSize.init(rawValue:)) ?? .medium
        self.subtitleBackground = defaults.bool(forKey: Keys.subtitleBackground)
        self.airPlayVideo = defaults.object(forKey: Keys.airPlayVideo) as? Bool ?? true
        self.useSystemCaptions = defaults.bool(forKey: Keys.useSystemCaptions)
        self.hideSpoilers = defaults.bool(forKey: Keys.hideSpoilers)
        self.dimSeenTitles = defaults.object(forKey: Keys.dimSeenTitles) as? Bool ?? true
        self.episodeAlerts = defaults.bool(forKey: Keys.episodeAlerts)
        self.editorialAlerts = defaults.bool(forKey: Keys.editorialAlerts)
        self.movieAlerts = defaults.bool(forKey: Keys.movieAlerts)
        self.mutedReminderTitles = Set(defaults.stringArray(forKey: Keys.mutedReminderTitles) ?? [])
        self.matchFrameRate = defaults.object(forKey: Keys.matchFrameRate) as? Bool ?? true
        self.upNextCountdown = defaults.object(forKey: Keys.upNextCountdown) as? Int ?? 10
        if defaults.object(forKey: Keys.showWatchProviders) == nil {
            self.showWatchProviders = true
        } else {
            self.showWatchProviders = defaults.bool(forKey: Keys.showWatchProviders)
        }
    }
}
