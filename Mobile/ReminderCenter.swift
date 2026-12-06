import OSLog
import SwiftUI
import UserNotifications

/// « New episode » reminders on the iPhone (ADR 0075): local notifications planned from the release calendar of the
/// active profile. No server and no push token: nothing leaves the device.
@MainActor
@Observable
final class EpisodeAlertsCenter {
    static let shared = EpisodeAlertsCenter()
    /// A reminder the viewer tapped: Ma liste opens that series on its season.
    var tapped: PosterRoute?

    @ObservationIgnored private let center = UNUserNotificationCenter.current()
    private static let log = Logger(subsystem: "com.h6245.plaid", category: "episode-alerts")

    /// Asks the system once; false when the viewer refuses now or refused before.
    func requestPermission() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
    }

    /// Replaces every pending reminder with `alerts`: planning again never doubles one.
    func schedule(_ alerts: [EpisodeAlert]) async {
        await clear()
        for alert in alerts {
            let content = UNMutableNotificationContent()
            content.title = alert.title
            content.body = alert.body
            content.sound = .default
            content.threadIdentifier = alert.seriesID
            content.userInfo = ["seriesID": alert.seriesID, "seriesName": alert.seriesName, "season": alert.season]
            let trigger = UNCalendarNotificationTrigger(dateMatching: alert.fireDate, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: alert.id, content: content, trigger: trigger))
        }
        let pending = await center.pendingNotificationRequests().filter { $0.identifier.hasPrefix(EpisodeAlerts.idPrefix) }
        Self.log.info("planned \(alerts.count), pending \(pending.count), first \(pending.first?.identifier ?? "-", privacy: .public)")
    }

    func clear() async {
        let ids = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(EpisodeAlerts.idPrefix) }
        center.removePendingNotificationRequests(withIdentifiers: ids)
    }

    /// The route a tapped reminder opens, read from what `schedule` stored.
    nonisolated static func route(from userInfo: [AnyHashable: Any]) -> PosterRoute? {
        guard let id = userInfo["seriesID"] as? String else { return nil }
        let item = MediaItem(id: id, name: userInfo["seriesName"] as? String ?? "", type: .series)
        return PosterRoute(item: item, sourceID: "alert|\(id)", season: userInfo["season"] as? Int)
    }
}

extension LibraryStore {
    /// The titles the calendar and the reminders follow: Ma liste, then the series in progress.
    var followedTitles: [MediaItem] {
        var inProgress = continueWatching(type: .series).map(\.item)
        #if DEBUG
        // `PLAID_DEBUG_FOLLOW=tmdb:81723,tmdb:1399` follows more series, as `-plaidDebugFollow` on the Apple TV.
        for id in (ProcessInfo.processInfo.environment["PLAID_DEBUG_FOLLOW"] ?? "").split(separator: ",") {
            inProgress.insert(MediaItem(id: String(id), name: "", type: .series), at: 0)
        }
        #endif
        return ReleaseCalendarModel.followed(myList: myList, inProgress: inProgress)
    }
}

/// Plans the reminders again each time the app comes forward, the list changes or the switch flips: dates move on
/// TMDB, and a reminder is only as fresh as the last opening.
struct EpisodeAlertsRefresh: ViewModifier {
    @Environment(LibraryStore.self) private var library
    @Environment(ProfileStore.self) private var profiles
    @Environment(\.scenePhase) private var scenePhase
    @State private var preferences = AppPreferences.shared

    private struct Trigger: Equatable {
        let active: Bool
        let enabled: Bool
        let titles: [String]
        let profile: UUID
    }

    func body(content: Content) -> some View {
        let titles = library.followedTitles
        content.task(id: Trigger(active: scenePhase == .active, enabled: preferences.episodeAlerts,
                                 titles: titles.map(\.id), profile: profiles.activeID)) {
            guard scenePhase == .active else { return }
            guard preferences.episodeAlerts else { return await EpisodeAlertsCenter.shared.clear() }
            // A new model each time: the kept dates come back at once, only stale titles ask TMDB again.
            let calendar = ReleaseCalendarModel()
            await calendar.load(items: titles, profileID: profiles.activeID)
            await EpisodeAlertsCenter.shared.schedule(EpisodeAlerts.plan(calendar.entries, now: Date()))
        }
    }
}

/// Ma liste's bell: turns the reminders on (asking the system the first time) or off.
struct EpisodeAlertsButton: View {
    @State private var preferences = AppPreferences.shared
    @State private var showsDenied = false
    @State private var showsEnabled = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        Button {
            Task { await toggle() }
        } label: {
            Image(systemName: preferences.episodeAlerts ? "bell.fill" : "bell")
        }
        .accessibilityLabel("Me prévenir des nouveaux épisodes")
        .accessibilityValue(preferences.episodeAlerts ? "Activé" : "Désactivé")
        .alert("Notifications désactivées", isPresented: $showsDenied) {
            Button("Ouvrir les Réglages") {
                if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
            }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Autorisez les notifications de Plaid dans les Réglages de l’iPhone pour être prévenu des nouveaux épisodes.")
        }
        .alert("C’est noté", isPresented: $showsEnabled) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Vous serez prévenu à 9 h le jour de sortie de chaque épisode des séries de votre liste et de celles en cours.")
        }
    }

    private func toggle() async {
        if preferences.episodeAlerts {
            preferences.episodeAlerts = false
        } else if await EpisodeAlertsCenter.shared.requestPermission() {
            preferences.episodeAlerts = true
            showsEnabled = true
        } else {
            showsDenied = true
        }
    }
}
