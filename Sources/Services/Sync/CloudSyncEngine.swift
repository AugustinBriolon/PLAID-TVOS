import Foundation
import Observation

/// Moteur de synchronisation multi-écrans (Cloudflare Workers + D1).
/// Synchronise de façon bidirectionnelle les profils, "Ma liste", l’historique de lecture (les extensions sont lues depuis le compte, ADR 0027).
@MainActor
@Observable
public final class CloudSyncEngine {
    public private(set) var isSyncing: Bool = false
    public private(set) var lastSyncDate: Date? = nil
    public private(set) var syncError: String? = nil
    /// Not a failure, but something the last send left out (profiles over the plan's limit).
    public private(set) var syncNotice: String? = nil

    private let auth: AuthService
    private let profiles: ProfileStore
    private let library: LibraryStore
    private let extensions: ExtensionStore
    private let defaults: UserDefaults

    @ObservationIgnored private var debounceTask: Task<Void, Never>?
    @ObservationIgnored private var lastPushAt = Date.distantPast

    nonisolated static func pushDelay(duringPlayback: Bool, sinceLastPush: TimeInterval) -> TimeInterval {
        duringPlayback ? max(3, 60 - sinceLastPush) : 3
    }

    /// The account refused this device's token (its session was signed out from the web).
    struct SessionRevoked: Error {}

    /// 402 is the plan, not a breakdown: say so instead of « Échec (402) ».
    nonisolated static func failureMessage(status: Int, sending: Bool) -> String {
        if status == 402 { return "La synchronisation fait partie des formules Pro et Ultra." }
        return sending ? "Échec de l'envoi (\(status))" : "Échec du téléchargement (\(status))"
    }

    nonisolated static func skippedProfilesNotice(_ count: Int) -> String? {
        guard count > 0 else { return nil }
        return count > 1
            ? "\(count) profils restent sur cet appareil : la limite de profils de votre formule est atteinte."
            : "1 profil reste sur cet appareil : la limite de profils de votre formule est atteinte."
    }

    public init(
        auth: AuthService = .shared,
        profiles: ProfileStore,
        library: LibraryStore,
        extensions: ExtensionStore,
        defaults: UserDefaults = AppGroup.defaults
    ) {
        self.auth = auth
        self.profiles = profiles
        self.library = library
        self.extensions = extensions
        self.defaults = defaults
        auth.willSignInToAnotherAccount = { [weak self] in self?.clearLocalHousehold() }
        if let ts = defaults.object(forKey: "plaid.lastSyncDate") as? Date {
            self.lastSyncDate = ts
        }
    }

    // MARK: - Synchronisation Complète (Pull puis Push)

    public func sync() async {
        guard auth.isAuthenticated, let token = auth.token else { return }
        guard !isSyncing else { return }

        isSyncing = true
        syncError = nil

        // Plan is not persisted locally (defaults to free until the Worker answers). Refresh first
        // or a cold launch always skips cloud pull — including extensions added on the web.
        await auth.refreshDevices()
        profiles.plan = auth.plan
        extensions.plan = auth.plan
        // Extensions are managed on the web portal for every plan, not only the cloud-sync ones.
        try? await refreshExtensions(token: auth.token ?? token)

        guard auth.limits.cloudSync else {
            isSyncing = false
            return
        }

        do {
            // Prefer the session token refreshDevices may have upgraded.
            let syncToken = auth.token ?? token
            try await pull(token: syncToken)
            if let pushToken = auth.token {
                try await push(token: pushToken)
                let now = Date()
                lastSyncDate = now
                defaults.set(now, forKey: "plaid.lastSyncDate")
            }
            profiles.plan = auth.plan
            extensions.plan = auth.plan
        } catch is SessionRevoked {
            // Signed out from another device: stop syncing, keep every local profile and history.
            auth.handleRevokedSession()
        } catch {
            syncError = error.localizedDescription
        }

        isSyncing = false
    }

    /// An app back from the background reads the account again: tvOS keeps Plaid suspended for days, so the list and
    /// progress changed on a phone never reached an Apple TV left open (capabilities n°6). At most once a minute.
    public func syncIfStale(now: Date = Date()) async {
        guard Self.isStale(lastSync: lastSyncDate, now: now) else { return }
        await sync()
    }

    nonisolated static func isStale(lastSync: Date?, now: Date) -> Bool {
        guard let lastSync else { return true }
        return now.timeIntervalSince(lastSync) >= 60
    }

    // MARK: - Pulse (ADR 0063)

    @ObservationIgnored private var lastStamp: String?
    @ObservationIgnored private var lastAccountRefresh = Date.distantPast

    /// One light request instead of a full account reload every minute and a separate cast poll: the account is
    /// reloaded only when its stamp changed (a plan bought elsewhere, an extension edited on the portal), or after
    /// five minutes without an answer. Returns what another screen handed to this one, when `receivesCast`.
    public func pulse(receivesCast: Bool) async -> CastRequest? {
        guard auth.isAuthenticated else { return nil }
        let (stamp, cast) = await auth.pulse(receivesCast: receivesCast)
        if Self.shouldReloadAccount(stamp: stamp, last: lastStamp, sinceLastReload: Date().timeIntervalSince(lastAccountRefresh)) {
            await refreshAccount()
            lastAccountRefresh = Date()
        }
        if let stamp { lastStamp = stamp }
        return cast
    }

    nonisolated static func shouldReloadAccount(stamp: String?, last: String?, sinceLastReload: TimeInterval) -> Bool {
        guard let stamp else { return sinceLastReload > 300 }
        return stamp != last
    }

    // MARK: - Light refresh

    /// Picks up what changed elsewhere (a plan bought on another screen, extensions edited on the portal)
    /// without the full pull/push of `sync()`. Called on foreground and on a timer.
    public func refreshAccount() async {
        guard auth.isAuthenticated, !isSyncing, let token = auth.token else { return }
        await auth.refreshDevices()
        profiles.plan = auth.plan
        extensions.plan = auth.plan
        try? await refreshExtensions(token: auth.token ?? token)
    }

    // MARK: - Extensions (read-only on the Apple TV, managed on the portal and the iPhone, ADR 0027)

    /// iPhone: adds or removes an extension of the account, then mirrors the account's list.
    public func changeExtension(_ manifestURL: String, adding: Bool) async throws {
        try await auth.changeAddon(manifestURL: manifestURL, adding: adding)
        if let token = auth.token { try? await refreshExtensions(token: token) }
    }

    /// Mirrors the account's extension list; adding and removing happen on the web portal or the iPhone.
    public func refreshExtensions(token: String) async throws {
        guard let url = URL(string: "\(auth.apiBaseURL)/api/account") else { throw URLError(.badURL) }
        var req = URLRequest(url: url)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        Self.applyDeviceHeaders(&req)
        let (data, response) = try await URLSession.shared.data(for: req)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let remote = json["addons"] as? [String] else { return }
        extensions.mirror(remote, byProfile: json["profileAddons"] as? [String: [String]] ?? [:])
        extensions.mirrorDownloadAllowlist(json["downloadAllowlist"] as? [String] ?? [])
    }

    // MARK: - Pull (Téléchargement des données distantes)

    public func pull(token: String) async throws {
        guard let url = URL(string: "\(auth.apiBaseURL)/api/sync/pull") else {
            throw URLError(.badURL)
        }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        Self.applyDeviceHeaders(&req)

        let (data, response) = try await URLSession.shared.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? -1
        if status == 401 { throw SessionRevoked() }
        guard status == 200 else {
            throw NSError(domain: "CloudSync", code: status, userInfo: [NSLocalizedDescriptionKey: Self.failureMessage(status: status, sending: false)])
        }

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        if let upgraded = json["token"] as? String {
            auth.adoptUpgradedToken(upgraded)
        }
        if let planRaw = json["plan"] as? String, let plan = PlaidPlan(rawValue: planRaw) {
            profiles.plan = plan
            extensions.plan = plan
        }

        let decoder = JSONDecoder()

        // 0. Profils supprimés ailleurs (ADR 0023)
        if let remoteDeleted = json["deletedProfiles"] as? [[String: Any]] {
            var deletions: [UUID: Date] = [:]
            for row in remoteDeleted {
                guard let id = (row["id"] as? String).flatMap(UUID.init(uuidString:)) else { continue }
                deletions[id] = Self.date(fromMilliseconds: row["deleted_at_ms"]) ?? Date()
            }
            profiles.applyRemoteDeletions(deletions)
        }

        // 1. Profils distants
        if let remoteProfilesJson = json["profiles"] as? [[String: Any]] {
            var parsedProfiles: [Profile] = []
            for item in remoteProfilesJson {
                guard let idStr = item["id"] as? String,
                      let id = UUID(uuidString: idStr),
                      let name = item["name"] as? String,
                      let avatarJsonStr = item["avatar_json"] as? String,
                      let avatarData = avatarJsonStr.data(using: .utf8),
                      let avatar = try? decoder.decode(ProfileAvatar.self, from: avatarData) else {
                    continue
                }
                parsedProfiles.append(Profile(id: id, name: name, avatar: avatar))
            }
            // Joining a foyer with an empty guest "Profil 1" takes the account roster — never upload
            // that placeholder as a new household profile (merge + push looked like "auto-create").
            let localLibraryEmpty = library.myList.isEmpty && library.allProgress.isEmpty
            if !parsedProfiles.isEmpty, profiles.shouldAdoptAccountProfiles, localLibraryEmpty {
                profiles.adoptRemote(parsedProfiles)
                library.switchProfile(to: profiles.activeID)
                extensions.switchProfile(to: profiles.activeID)
            } else if !parsedProfiles.isEmpty {
                profiles.mergeProfiles(parsedProfiles)
            }
        }

        // 3. Ma liste distante + tombstones
        var remoteDeletedMyListByProfile: [UUID: [String: Date]] = [:]
        if let remoteDeletedMyList = json["deletedMyList"] as? [[String: Any]] {
            for row in remoteDeletedMyList {
                guard let profIdStr = row["profile_id"] as? String,
                      let profId = UUID(uuidString: profIdStr),
                      let itemId = row["item_id"] as? String,
                      let deletedAt = Self.date(fromMilliseconds: row["deleted_at_ms"]) else {
                    continue
                }
                remoteDeletedMyListByProfile[profId, default: [:]][itemId] = max(
                    remoteDeletedMyListByProfile[profId]?[itemId] ?? .distantPast,
                    deletedAt
                )
            }
        }

        if let remoteMyList = json["myList"] as? [[String: Any]] {
            var activeItems: [MediaItem] = []
            var activeTimestamps: [String: Date] = [:]
            var itemsByProfile: [UUID: [MediaItem]] = [:]
            var timestampsByProfile: [UUID: [String: Date]] = [:]

            for row in remoteMyList {
                guard let profIdStr = row["profile_id"] as? String,
                      let profId = UUID(uuidString: profIdStr),
                      let itemJsonStr = row["item_json"] as? String,
                      let itemData = itemJsonStr.data(using: .utf8),
                      let item = try? decoder.decode(MediaItem.self, from: itemData) else {
                    continue
                }
                let addedAt = Self.date(fromMilliseconds: row["updated_at_ms"]) ?? .distantPast

                if profId == library.profileID {
                    activeItems.append(item)
                    activeTimestamps[item.id] = addedAt
                } else {
                    itemsByProfile[profId, default: []].append(item)
                    timestampsByProfile[profId, default: [:]][item.id] = addedAt
                }
            }

            library.mergeRemote(
                items: activeItems,
                remoteTimestamps: activeTimestamps,
                remoteDeletions: remoteDeletedMyListByProfile[library.profileID] ?? [:]
            )

            let otherMyListProfiles = Set(itemsByProfile.keys).union(remoteDeletedMyListByProfile.keys)
                .filter { $0 != library.profileID }
            for profId in otherMyListProfiles {
                mergeInactiveProfileMyList(
                    profileID: profId,
                    remoteItems: itemsByProfile[profId] ?? [],
                    remoteTimestamps: timestampsByProfile[profId] ?? [:],
                    remoteDeletions: remoteDeletedMyListByProfile[profId] ?? [:],
                    decoder: decoder
                )
            }
        }

        // 3b. "J'aime" / "Je n'aime pas" (ADR 0040)
        if let remoteFeedback = json["feedback"] as? [[String: Any]] {
            var byProfile: [UUID: [RemoteFeedback]] = [:]
            for row in remoteFeedback {
                guard let profIdStr = row["profile_id"] as? String, let profId = UUID(uuidString: profIdStr),
                      let titleID = row["title_id"] as? String,
                      let updatedAt = Self.date(fromMilliseconds: row["updated_at_ms"]) else { continue }
                let item = (row["item_json"] as? String)?.data(using: .utf8).flatMap { try? decoder.decode(MediaItem.self, from: $0) }
                let value = (row["value"] as? String).flatMap(TitleFeedback.init(rawValue:))
                byProfile[profId, default: []].append(RemoteFeedback(titleID: titleID, item: item, value: value, updatedAt: updatedAt))
            }
            for (profId, rows) in byProfile {
                if profId == library.profileID {
                    library.mergeRemoteFeedback(rows)
                } else {
                    mergeInactiveProfileFeedback(profileID: profId, remote: rows, decoder: decoder)
                }
            }
        }

        // 4. Progression de lecture distante + tombstones
        var remoteDeletedProgressByProfile: [UUID: [String: Date]] = [:]
        if let remoteDeletedProgress = json["deletedProgress"] as? [[String: Any]] {
            for row in remoteDeletedProgress {
                guard let profIdStr = row["profile_id"] as? String,
                      let profId = UUID(uuidString: profIdStr),
                      let videoId = row["video_id"] as? String,
                      let deletedAt = Self.date(fromMilliseconds: row["deleted_at_ms"]) else {
                    continue
                }
                remoteDeletedProgressByProfile[profId, default: [:]][videoId] = max(
                    remoteDeletedProgressByProfile[profId]?[videoId] ?? .distantPast,
                    deletedAt
                )
            }
        }

        if let remoteProgress = json["progress"] as? [[String: Any]] {
            var activeProgress: [PlaybackProgress] = []
            var progressByProfile: [UUID: [PlaybackProgress]] = [:]

            for row in remoteProgress {
                guard let profIdStr = row["profile_id"] as? String,
                      let profId = UUID(uuidString: profIdStr),
                      let itemJsonStr = row["item_json"] as? String,
                      let itemData = itemJsonStr.data(using: .utf8),
                      let progressEntry = try? decoder.decode(PlaybackProgress.self, from: itemData) else {
                    continue
                }

                if profId == library.profileID {
                    activeProgress.append(progressEntry)
                } else {
                    progressByProfile[profId, default: []].append(progressEntry)
                }
            }

            library.mergeRemote(
                progress: activeProgress,
                remoteDeletions: remoteDeletedProgressByProfile[library.profileID] ?? [:]
            )

            let otherProgressProfiles = Set(progressByProfile.keys).union(remoteDeletedProgressByProfile.keys)
                .filter { $0 != library.profileID }
            for profId in otherProgressProfiles {
                mergeInactiveProfileProgress(
                    profileID: profId,
                    remoteEntries: progressByProfile[profId] ?? [],
                    remoteDeletions: remoteDeletedProgressByProfile[profId] ?? [:],
                    decoder: decoder
                )
            }
        }
    }

    // MARK: - Push (Envoi des données locales)

    public func push(token: String) async throws {
        // Back on the free plan: sync is not part of it. Sending anyway showed « Échec de l'envoi (402) » for good.
        guard auth.limits.cloudSync else { return }
        guard let url = URL(string: "\(auth.apiBaseURL)/api/sync/push") else {
            throw URLError(.badURL)
        }

        let encoder = JSONEncoder()
        // Sorted keys keep each row's fingerprint stable from one launch to the next.
        encoder.outputFormatting = .sortedKeys
        let decoder = JSONDecoder()

        // Only rows that changed since the last successful push are sent (ADR 0053).
        let account = auth.accountEmail ?? ""
        let now = Date()
        let previous = PushDelta.load(from: defaults)
        let full = previous?.isFullPushDue(for: account, now: now) ?? true
        var current: [String: String] = [:]
        func mustSend(_ key: String, _ row: [String: Any]) -> Bool {
            let fingerprint = PushDelta.fingerprint(of: row)
            current[key] = fingerprint
            return full || previous?.hasChanged(key: key, fingerprint: fingerprint) ?? true
        }

        // 1. Profils
        var profilesPayload: [[String: Any]] = []
        for (index, p) in profiles.profiles.enumerated() {
            // Lowercase: D1 UNIQUE(account_id, id) is case-sensitive; web already stores lowercase.
            let row: [String: Any] = [
                "id": p.id.uuidString.lowercased(),
                "name": p.name,
                "avatar": [
                    "color": p.avatar.color.rawValue,
                    "symbol": p.avatar.symbol.rawValue
                ],
                "sortOrder": index
            ]
            if mustSend("profile|\(p.id.uuidString.lowercased())", row) { profilesPayload.append(row) }
        }

        // 2. Progression + suppressions de progression
        var progressPayload: [[String: Any]] = []
        var deletedProgressPayload: [[String: Any]] = []
        for p in profiles.profiles {
            let entries: [PlaybackProgress]
            let deletedMap: [String: Date]
            if p.id == library.profileID {
                entries = library.allProgress
                deletedMap = library.deletedProgressEntries
            } else {
                entries = defaults.data(forKey: StorageKey.progress(p.id))
                    .flatMap { try? decoder.decode([PlaybackProgress].self, from: $0) } ?? []
                deletedMap = defaults.data(forKey: StorageKey.deletedProgress(p.id))
                    .flatMap { try? decoder.decode([String: Date].self, from: $0) } ?? [:]
            }

            for entry in entries {
                if let entryData = try? encoder.encode(entry),
                   let entryJsonStr = String(data: entryData, encoding: .utf8) {
                    let row: [String: Any] = [
                        "profileId": p.id.uuidString.lowercased(),
                        "videoId": entry.id,
                        "item": entryJsonStr,
                        "position": entry.position,
                        "duration": entry.duration,
                        "updatedAtMs": Self.milliseconds(from: entry.updatedAt)
                    ]
                    if mustSend("progress|\(p.id.uuidString.lowercased())|\(entry.id)", row) { progressPayload.append(row) }
                }
            }

            for (videoId, deletedAt) in deletedMap {
                let row: [String: Any] = [
                    "profileId": p.id.uuidString.lowercased(),
                    "videoId": videoId,
                    "deletedAtMs": Self.milliseconds(from: deletedAt)
                ]
                if mustSend("deletedProgress|\(p.id.uuidString.lowercased())|\(videoId)", row) { deletedProgressPayload.append(row) }
            }
        }

        // 3. Ma liste + suppressions de Ma liste
        var myListPayload: [[String: Any]] = []
        var deletedMyListPayload: [[String: Any]] = []
        for p in profiles.profiles {
            let items: [MediaItem]
            let timestamps: [String: Date]
            let deletedMap: [String: Date]
            if p.id == library.profileID {
                items = library.myList
                timestamps = [:]
                deletedMap = library.deletedMyListEntries
            } else {
                items = defaults.data(forKey: StorageKey.myList(p.id))
                    .flatMap { try? decoder.decode([MediaItem].self, from: $0) } ?? []
                timestamps = defaults.data(forKey: StorageKey.myListTimestamps(p.id))
                    .flatMap { try? decoder.decode([String: Date].self, from: $0) } ?? [:]
                deletedMap = defaults.data(forKey: StorageKey.deletedMyList(p.id))
                    .flatMap { try? decoder.decode([String: Date].self, from: $0) } ?? [:]
            }

            for item in items {
                if let itemData = try? encoder.encode(item),
                   let itemJsonStr = String(data: itemData, encoding: .utf8) {
                    let addedAt = (p.id == library.profileID ? library.myListAddedAt(for: item.id) : timestamps[item.id])
                        ?? Date(timeIntervalSince1970: 0)
                    let row: [String: Any] = [
                        "profileId": p.id.uuidString.lowercased(),
                        "itemId": item.id,
                        "item": itemJsonStr,
                        "addedAtMs": Self.milliseconds(from: addedAt)
                    ]
                    if mustSend("myList|\(p.id.uuidString.lowercased())|\(item.id)", row) { myListPayload.append(row) }
                }
            }

            for (itemId, deletedAt) in deletedMap {
                let row: [String: Any] = [
                    "profileId": p.id.uuidString.lowercased(),
                    "itemId": itemId,
                    "deletedAtMs": Self.milliseconds(from: deletedAt)
                ]
                if mustSend("deletedMyList|\(p.id.uuidString.lowercased())|\(itemId)", row) { deletedMyListPayload.append(row) }
            }
        }

        // 3c. "J'aime" / "Je n'aime pas", withdrawals included (ADR 0040)
        var feedbackPayload: [[String: Any]] = []
        for p in profiles.profiles {
            let entries: [FeedbackEntry]
            let withdrawn: [String: Date]
            if p.id == library.profileID {
                entries = library.feedbackEntries
                withdrawn = library.withdrawnFeedbackEntries
            } else {
                entries = defaults.data(forKey: StorageKey.feedback(p.id)).flatMap { try? decoder.decode([FeedbackEntry].self, from: $0) } ?? []
                withdrawn = defaults.data(forKey: StorageKey.withdrawnFeedback(p.id)).flatMap { try? decoder.decode([String: Date].self, from: $0) } ?? [:]
            }
            let profileId = p.id.uuidString.lowercased()
            for entry in entries {
                var row: [String: Any] = ["profileId": profileId, "itemId": entry.id, "value": entry.value.rawValue,
                                          "updatedAtMs": Self.milliseconds(from: entry.updatedAt)]
                if let data = try? encoder.encode(entry.item), let json = String(data: data, encoding: .utf8) { row["item"] = json }
                if mustSend("feedback|\(profileId)|\(entry.id)", row) { feedbackPayload.append(row) }
            }
            for (titleID, at) in withdrawn {
                let row: [String: Any] = ["profileId": profileId, "itemId": titleID, "value": NSNull(), "updatedAtMs": Self.milliseconds(from: at)]
                if mustSend("feedback|\(profileId)|\(titleID)", row) { feedbackPayload.append(row) }
            }
        }

        // 5. Profils supprimés
        let reportedDeletions = profiles.deletedProfiles
        let deletedProfilesPayload: [[String: Any]] = reportedDeletions.map { id, date in
            ["id": id.uuidString.lowercased(), "deletedAtMs": Self.milliseconds(from: date)]
        }

        let changes: [[[String: Any]]] = [
            profilesPayload, deletedProfilesPayload, progressPayload, deletedProgressPayload,
            myListPayload, deletedMyListPayload, feedbackPayload
        ]
        if changes.allSatisfy(\.isEmpty) { return }

        let body: [String: Any] = [
            "profiles": profilesPayload,
            "deletedProfiles": deletedProfilesPayload,
            "progress": progressPayload,
            "deletedProgress": deletedProgressPayload,
            "myList": myListPayload,
            "deletedMyList": deletedMyListPayload,
            "feedback": feedbackPayload
        ]

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        Self.applyDeviceHeaders(&req)
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? -1
        if status == 401 { throw SessionRevoked() }
        guard status == 200 else {
            throw NSError(domain: "CloudSync", code: status, userInfo: [NSLocalizedDescriptionKey: Self.failureMessage(status: status, sending: true)])
        }
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        if let upgraded = json?["token"] as? String {
            auth.adoptUpgradedToken(upgraded)
        }
        // Profiles the account refused for being over the plan's limit: they stay on this device only.
        syncNotice = (json?["skippedProfiles"] as? Int).flatMap(Self.skippedProfilesNotice)
        profiles.clearReportedDeletions(Set(reportedDeletions.keys))
        (previous ?? PushDelta(account: account))
            .recording(current: current, for: account, full: full, at: now)
            .save(to: defaults)
    }

    /// Déclenche un envoi après délai d'inactivité (debounced).
    /// Push only: a full sync would pull first and overwrite the local edit we are trying to upload.
    /// `duringPlayback`: the position saved every 10 s is sent at most once a minute (another screen resumes within
    /// a minute of the truth); the end of playback and every edit still go out after 3 s.
    public func triggerPushDebounced(duringPlayback: Bool = false) {
        debounceTask?.cancel()
        let delay = Self.pushDelay(duringPlayback: duringPlayback, sinceLastPush: Date().timeIntervalSince(lastPushAt))
        debounceTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard let self, !Task.isCancelled, let token = self.auth.token else { return }
            do {
                self.lastPushAt = Date()
                try await self.push(token: token)
            } catch is SessionRevoked {
                self.auth.handleRevokedSession()
            } catch {
                self.syncError = error.localizedDescription
            }
        }
    }

    // MARK: - Helpers

    private static func applyDeviceHeaders(_ request: inout URLRequest) {
        let device = DeviceIdentity.current
        request.setValue(device.headerName, forHTTPHeaderField: "X-Device-Name")
        request.setValue(device.headerModel, forHTTPHeaderField: "X-Device-Model")
        request.setValue("tv", forHTTPHeaderField: "X-Client-Kind")
        request.setValue(DeviceIdentity.appVersionHeader, forHTTPHeaderField: "X-App-Version")
    }

    private static func date(fromMilliseconds value: Any?) -> Date? {
        guard let num = value as? NSNumber else { return nil }
        return Date(timeIntervalSince1970: num.doubleValue / 1000.0)
    }

    private static func milliseconds(from date: Date) -> Int64 {
        Int64((date.timeIntervalSince1970 * 1000.0).rounded())
    }

    /// Same rule as the active profile's `LibraryStore.mergeRemoteFeedback`, on another profile's stored opinions.
    private func mergeInactiveProfileFeedback(profileID: UUID, remote: [RemoteFeedback], decoder: JSONDecoder) {
        let entriesKey = StorageKey.feedback(profileID)
        let withdrawnKey = StorageKey.withdrawnFeedback(profileID)
        let stored = defaults.data(forKey: entriesKey).flatMap { try? decoder.decode([FeedbackEntry].self, from: $0) } ?? []
        let withdrawn = defaults.data(forKey: withdrawnKey).flatMap { try? decoder.decode([String: Date].self, from: $0) } ?? [:]
        let entries = Dictionary(stored.map { ($0.id, $0) }, uniquingKeysWith: { $0.updatedAt > $1.updatedAt ? $0 : $1 })
        let merged = LibraryStore.mergedFeedback(entries: entries, withdrawn: withdrawn, remote: remote)
        let encoder = JSONEncoder()
        if let data = try? encoder.encode(Array(merged.entries.values)) { defaults.set(data, forKey: entriesKey) }
        if let data = try? encoder.encode(merged.withdrawn) { defaults.set(data, forKey: withdrawnKey) }
    }

    private func mergeInactiveProfileMyList(
        profileID: UUID,
        remoteItems: [MediaItem],
        remoteTimestamps: [String: Date],
        remoteDeletions: [String: Date],
        decoder: JSONDecoder
    ) {
        let listKey = StorageKey.myList(profileID)
        let tsKey = StorageKey.myListTimestamps(profileID)
        let delKey = StorageKey.deletedMyList(profileID)

        var list = defaults.data(forKey: listKey).flatMap { try? decoder.decode([MediaItem].self, from: $0) } ?? []
        var timestamps = defaults.data(forKey: tsKey).flatMap { try? decoder.decode([String: Date].self, from: $0) } ?? [:]
        var deletions = defaults.data(forKey: delKey).flatMap { try? decoder.decode([String: Date].self, from: $0) } ?? [:]

        for (id, remoteDel) in remoteDeletions {
            if remoteDel > (deletions[id] ?? .distantPast) {
                deletions[id] = remoteDel
            }
            if remoteDel > (timestamps[id] ?? .distantPast) {
                list.removeAll { $0.id == id }
                timestamps.removeValue(forKey: id)
            }
        }

        for item in remoteItems {
            let remoteAdded = remoteTimestamps[item.id] ?? .distantPast
            if let localDel = deletions[item.id] {
                if remoteAdded > localDel {
                    deletions.removeValue(forKey: item.id)
                } else {
                    continue
                }
            }
            if !list.contains(where: { $0.id == item.id }) {
                list.append(item)
                if remoteAdded > (timestamps[item.id] ?? .distantPast) {
                    timestamps[item.id] = remoteAdded
                }
            }
        }

        let encoder = JSONEncoder()
        if let d = try? encoder.encode(list) { defaults.set(d, forKey: listKey) }
        if let d = try? encoder.encode(timestamps) { defaults.set(d, forKey: tsKey) }
        if let d = try? encoder.encode(deletions) { defaults.set(d, forKey: delKey) }
    }

    private func mergeInactiveProfileProgress(
        profileID: UUID,
        remoteEntries: [PlaybackProgress],
        remoteDeletions: [String: Date],
        decoder: JSONDecoder
    ) {
        let progKey = StorageKey.progress(profileID)
        let delKey = StorageKey.deletedProgress(profileID)

        let existing = defaults.data(forKey: progKey).flatMap { try? decoder.decode([PlaybackProgress].self, from: $0) } ?? []
        var dict = Dictionary(existing.map { ($0.id, $0) }, uniquingKeysWith: { $0.updatedAt > $1.updatedAt ? $0 : $1 })
        var deletions = defaults.data(forKey: delKey).flatMap { try? decoder.decode([String: Date].self, from: $0) } ?? [:]

        for (videoID, remoteDel) in remoteDeletions {
            if remoteDel > (deletions[videoID] ?? .distantPast) {
                deletions[videoID] = remoteDel
            }
            if let cur = dict[videoID], !cur.isFinished, remoteDel > cur.updatedAt {
                dict.removeValue(forKey: videoID)
            }
        }

        for entry in remoteEntries {
            if let localDel = deletions[entry.id] {
                if entry.updatedAt > localDel {
                    deletions.removeValue(forKey: entry.id)
                } else {
                    continue
                }
            }
            if let cur = dict[entry.id] {
                if entry.updatedAt > cur.updatedAt { dict[entry.id] = entry }
            } else {
                dict[entry.id] = entry
            }
        }

        let encoder = JSONEncoder()
        if let d = try? encoder.encode(Array(dict.values)) { defaults.set(d, forKey: progKey) }
        if let d = try? encoder.encode(deletions) { defaults.set(d, forKey: delKey) }
    }

    // MARK: - Logout

    /// « Continuer sans compte »: a device the account signed out starts again from a blank guest profile, as the
    /// owner asked (ADR 0066 amendment); a device that never had an account keeps its profiles.
    public func continueWithoutAccount() {
        if auth.wasSignedOutRemotely, !auth.isAuthenticated { clearLocalHousehold() }
        auth.dismissWelcome()
    }

    /// Intentional sign-out / account deletion: drop synced household data so the next login starts clean.
    /// A remote revoke keeps local data until the welcome screen's choice (`continueWithoutAccount`).
    public func clearLocalHousehold() {
        debounceTask?.cancel()
        debounceTask = nil
        isSyncing = false
        syncError = nil
        lastSyncDate = nil
        defaults.removeObject(forKey: "plaid.lastSyncDate")
        defaults.removeObject(forKey: StorageKey.pushDelta)

        profiles.resetToGuest()
        library.adoptProfile(profiles.activeID)
        extensions.reset()
    }
}
