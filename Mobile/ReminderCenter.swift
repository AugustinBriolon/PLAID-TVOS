import OSLog
import SwiftUI
import UserNotifications

/// Local notifications on the iPhone: « new episode » reminders planned from the release calendar (ADR 0075) and
/// Plaid's event notices read from the owner's signed list (ADR 0076). No push token: nothing about the viewer leaves
/// the device.
@MainActor
@Observable
final class ReminderCenter {
    static let shared = ReminderCenter()
    /// A reminder the viewer tapped: Ma liste opens that title.
    var tapped: PosterRoute?
    /// Raised by the system's « Réglages des notifications de Plaid » link: the Notifications page opens.
    var showsSettings = false

    @ObservationIgnored private let center = UNUserNotificationCenter.current()
    private static let log = Logger(subsystem: "com.h6245.plaid", category: "reminders")

    /// Asks the system once; false when the viewer refuses now or refused before. `providesAppNotificationSettings`
    /// puts a link to Plaid's own Notifications page in the system settings, where events can be turned off.
    func requestPermission() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound, .providesAppNotificationSettings])) ?? false
    }

    func isDenied() async -> Bool { await center.notificationSettings().authorizationStatus == .denied }

    /// Replaces every pending reminder whose id starts with `prefix`: planning again never doubles one. Events come
    /// without sound and do not light the screen (`passive`): they can wait until the viewer looks.
    func schedule(_ reminders: [Reminder], prefix: String) async {
        await clear(prefix)
        let quiet = prefix == EditorialFeed.idPrefix
        for reminder in reminders {
            let content = UNMutableNotificationContent()
            content.title = reminder.title
            content.body = reminder.body
            content.sound = quiet ? nil : .default
            content.interruptionLevel = quiet ? .passive : .active
            content.threadIdentifier = quiet ? "editorial" : reminder.titleID
            content.userInfo = ["titleID": reminder.titleID, "titleName": reminder.titleName,
                                "type": reminder.mediaType.rawValue, "season": reminder.season as Any]
            let trigger = UNCalendarNotificationTrigger(dateMatching: reminder.fireDate, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: reminder.id, content: content, trigger: trigger))
        }
        let pending = await center.pendingNotificationRequests().filter { $0.identifier.hasPrefix(prefix) }
        Self.log.info("\(prefix, privacy: .public) planned \(reminders.count), pending \(pending.count)")
    }

    func clear(_ prefix: String) async {
        let ids = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
        center.removePendingNotificationRequests(withIdentifiers: ids)
    }

    /// The route a tapped reminder opens, read from what `schedule` stored. Only a TMDB title: nothing else can open.
    nonisolated static func route(from userInfo: [AnyHashable: Any]) -> PosterRoute? {
        guard let id = userInfo["titleID"] as? String, id.range(of: #"^tmdb:\d{1,9}$"#, options: .regularExpression) != nil else { return nil }
        let type = (userInfo["type"] as? String).flatMap(MediaType.init(rawValue:)) ?? .series
        let item = MediaItem(id: id, name: userInfo["titleName"] as? String ?? "", type: type)
        return PosterRoute(item: item, sourceID: "alert|\(id)", season: userInfo["season"] as? Int)
    }
}

/// The owner's signed list of event notices, fetched at most every six hours and kept verified-on-read: what is stored
/// on the device is checked against the pinned key again each time, never trusted because it is already here.
enum EditorialInbox {
    private static let feedKey = "editorial.feed"
    private static let issuedAtKey = "editorial.issuedAt"
    private static let fetchedAtKey = "editorial.fetchedAt"
    private static let refetchAfter: TimeInterval = 6 * 60 * 60
    private static let log = Logger(subsystem: "com.h6245.plaid", category: "editorial")

    @MainActor
    static func notices(now: Date = Date()) async -> [EditorialFeed.Notice] {
        let defaults = UserDefaults.standard
        let fetchedAt = defaults.object(forKey: fetchedAtKey) as? Date ?? .distantPast
        if now.timeIntervalSince(fetchedAt) > refetchAfter { await fetch(defaults: defaults, now: now) }
        guard let stored = defaults.data(forKey: feedKey) else { return [] }
        return (try? EditorialFeed.open(stored).notices) ?? []
    }

    /// Turning events on fetches at once, not at the next six-hour mark.
    static func forgetFetch() { UserDefaults.standard.removeObject(forKey: fetchedAtKey) }

    @MainActor
    private static func fetch(defaults: UserDefaults, now: Date) async {
        guard let url = URL(string: "\(AuthService.shared.apiBaseURL)/api/editorial") else { return }
        // No account, no cookie, no identifier: the same public list for everyone.
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.httpShouldHandleCookies = false
        guard let (data, response) = try? await URLSession(configuration: .ephemeral).data(for: request),
              let status = (response as? HTTPURLResponse)?.statusCode else { return }
        defaults.set(now, forKey: fetchedAtKey)
        if status == 204 { return defaults.removeObject(forKey: feedKey) }
        guard status == 200 else { return }
        let lastIssuedAt = (defaults.object(forKey: issuedAtKey) as? NSNumber)?.int64Value ?? 0
        do {
            let feed = try EditorialFeed.open(data, notOlderThan: lastIssuedAt)
            defaults.set(data, forKey: feedKey)
            defaults.set(NSNumber(value: feed.issuedAt), forKey: issuedAtKey)
        } catch {
            // A forged, replayed or broken list changes nothing: the last good one stays.
            log.error("refused: \(String(describing: error), privacy: .public)")
        }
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

/// Plans both kinds of reminders again each time the app comes forward, the list changes or a switch flips: dates
/// move on TMDB, the owner edits the list, and a reminder is only as fresh as the last opening.
/// Also opens Ma liste for a tapped reminder (`showsMyList`) and the Notifications page from the system settings.
struct RemindersRefresh: ViewModifier {
    let showsMyList: () -> Void
    @Environment(LibraryStore.self) private var library
    @Environment(ProfileStore.self) private var profiles
    @Environment(\.scenePhase) private var scenePhase
    @State private var preferences = AppPreferences.shared

    private struct Trigger: Equatable {
        let active: Bool
        let series: Bool
        let movies: Bool
        let muted: Set<String>
        let events: Bool
        let titles: [String]
        let profile: UUID
    }

    func body(content: Content) -> some View {
        @Bindable var center = ReminderCenter.shared
        let titles = library.followedTitles
        let trigger = Trigger(active: scenePhase == .active, series: preferences.episodeAlerts, movies: preferences.movieAlerts,
                              muted: preferences.mutedReminderTitles, events: preferences.editorialAlerts,
                              titles: titles.map(\.id), profile: profiles.activeID)
        content
            .onChange(of: center.tapped, initial: true) { _, route in
                guard route != nil else { return }
                center.showsSettings = false
                showsMyList()
            }
            .sheet(isPresented: $center.showsSettings) { NotificationSettingsView() }
            .task(id: trigger) {
                guard trigger.active else { return }
                await plan(trigger, titles: titles)
            }
    }

    private func plan(_ trigger: Trigger, titles: [MediaItem]) async {
        let center = ReminderCenter.shared
        if trigger.series || trigger.movies {
            // A new model each time: the kept dates come back at once, only stale titles ask TMDB again.
            let calendar = ReleaseCalendarModel()
            await calendar.load(items: titles, profileID: trigger.profile)
            let reminders = EpisodeAlerts.plan(calendar.entries, now: Date(), series: trigger.series, movies: trigger.movies,
                                               muted: trigger.muted)
            await center.schedule(reminders, prefix: EpisodeAlerts.idPrefix)
        } else {
            await center.clear(EpisodeAlerts.idPrefix)
        }
        if trigger.events {
            let notices = await EditorialInbox.notices()
            await center.schedule(EditorialFeed.plan(notices, followed: Set(titles.map(\.id)), now: Date()),
                                  prefix: EditorialFeed.idPrefix)
        } else {
            await center.clear(EditorialFeed.idPrefix)
        }
    }
}

/// Ma liste's bell: opens the Notifications page. Filled when any reminder is on.
struct RemindersButton: View {
    @State private var preferences = AppPreferences.shared
    @State private var showsSettings = false

    private var anyOn: Bool { preferences.episodeAlerts || preferences.movieAlerts || preferences.editorialAlerts }

    var body: some View {
        Button { showsSettings = true } label: { Image(systemName: anyOn ? "bell.fill" : "bell") }
            .accessibilityLabel("Notifications")
            .sheet(isPresented: $showsSettings) { NotificationSettingsView() }
            // A tapped reminder opens its title: the page must not stay over it.
            .onChange(of: ReminderCenter.shared.tapped) { _, route in if route != nil { showsSettings = false } }
    }
}

/// Special notices first: they are the ones the viewer opts into (guideline 4.5.4: own switch, off by default, consent
/// wording beside it, turned off here). Then the automatic ones, series and films, each with a switch per title.
struct NotificationSettingsView: View {
    @Environment(LibraryStore.self) private var library
    @Environment(ProfileStore.self) private var profiles
    @State private var preferences = AppPreferences.shared
    @State private var calendar = ReleaseCalendarModel()
    @State private var denied = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        let followed = library.followedTitles
        NavigationStack {
            List {
                Section {
                    Toggle("Événements Plaid", isOn: binding(\.editorialAlerts)).tint(Theme.Palette.match)
                } header: {
                    Text("Notifications spéciales")
                } footer: {
                    Text("J’accepte de recevoir les annonces spéciales de Plaid : films très attendus et séries populaires choisis par l’équipe. Au plus trois par semaine, jamais la nuit, sans son. Désactivable ici à tout moment.")
                }
                titles(followed.filter { $0.type == .series }, master: "Nouveaux épisodes", keyPath: \.episodeAlerts,
                       header: "Séries · automatique", empty: "Ajoutez des séries à Ma liste pour les suivre ici.",
                       footer: "À 9 h le jour de sortie de chaque épisode. Choisissez série par série.")
                titles(followed.filter { $0.type == .movie }, master: "Sorties de films", keyPath: \.movieAlerts,
                       header: "Films · automatique", empty: "Ajoutez des films à Ma liste pour les suivre ici.",
                       footer: "À 9 h le jour de la sortie du film. Choisissez film par film.")
                if denied {
                    Section {
                        Button("Autoriser dans les Réglages") {
                            if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                        }
                    } footer: {
                        Text("Les notifications de Plaid sont désactivées dans les Réglages de l’iPhone.")
                    }
                }
            }
            .navigationTitle("Notifications")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("OK") { dismiss() } } }
            .task { denied = await ReminderCenter.shared.isDenied() }
            // Names, posters and next dates of the followed titles: kept on the device, so this is usually instant.
            .task(id: followed.map(\.id)) { await calendar.load(items: followed, profileID: profiles.activeID) }
        }
    }

    /// A kind's switch, then one switch per followed title of that kind, greyed while the kind is off.
    @ViewBuilder
    private func titles(_ items: [MediaItem], master: String, keyPath: ReferenceWritableKeyPath<AppPreferences, Bool>,
                        header: String, empty: String, footer: String) -> some View {
        Section {
            Toggle(master, isOn: binding(keyPath)).tint(Theme.Palette.match)
            if items.isEmpty {
                Text(empty).foregroundStyle(Theme.Palette.textSecondary)
            }
            ForEach(items) { item in
                ReminderTitleRow(item: shown(item), next: nextDate(of: item), isOn: Binding(
                    get: { !preferences.mutedReminderTitles.contains(item.id) },
                    set: { on in
                        if on { preferences.mutedReminderTitles.remove(item.id) } else { preferences.mutedReminderTitles.insert(item.id) }
                    }
                ))
                .disabled(!preferences[keyPath: keyPath])
            }
        } header: {
            Text(header)
        } footer: {
            Text(footer)
        }
    }

    /// The library's item, or TMDB's name and poster where the library has none.
    private func shown(_ item: MediaItem) -> MediaItem {
        guard item.name.isEmpty || item.poster == nil else { return item }
        return calendar.entries.first { $0.title.id == item.id }?.title ?? item
    }

    private func nextDate(of item: MediaItem) -> Date? {
        let today = ReleaseCalendar.day(of: Date())
        return calendar.entries.filter { $0.title.id == item.id && $0.date >= today }.map(\.date).min()
    }

    /// Turning a kind on asks the system first; it stays off when notifications are refused.
    private func binding(_ keyPath: ReferenceWritableKeyPath<AppPreferences, Bool>) -> Binding<Bool> {
        Binding(get: { preferences[keyPath: keyPath] }, set: { on in
            guard on else { return preferences[keyPath: keyPath] = false }
            Task {
                if await ReminderCenter.shared.requestPermission() {
                    if keyPath == \AppPreferences.editorialAlerts { EditorialInbox.forgetFetch() }
                    preferences[keyPath: keyPath] = true
                    denied = false
                } else {
                    denied = true
                }
            }
        })
    }
}

/// One followed title: poster, name, when it comes out next, and its own switch.
private struct ReminderTitleRow: View {
    let item: MediaItem
    let next: Date?
    @Binding var isOn: Bool
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Toggle(isOn: $isOn) {
            HStack(spacing: Theme.Spacing.s) {
                RemoteImage(url: item.posterURL, maxPixel: 120, placeholderSymbol: item.type == .movie ? "film" : "tv")
                    .frame(width: 34, height: 51)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name.isEmpty ? "Titre" : item.name).lineLimit(1)
                    Text(next.map { "Prochaine sortie : \(ReleaseCalendar.dayLabel($0, today: ReleaseCalendar.day(of: Date())))" } ?? "Aucune date annoncée")
                        .font(.caption).foregroundStyle(Theme.Palette.textSecondary)
                }
            }
            .opacity(isEnabled ? 1 : 0.5)
        }
        .tint(Theme.Palette.match)
    }
}
