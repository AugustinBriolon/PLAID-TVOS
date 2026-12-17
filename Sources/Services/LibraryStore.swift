import Foundation
import Observation

/// "Ma liste" and watch progress of one profile, persisted as JSON in the shared UserDefaults (ADR 0004, 0014).
@MainActor
@Observable
public final class LibraryStore {
    public nonisolated static let finishedThreshold = PlaybackProgress.finishedThreshold
    public nonisolated static let minimumResumeSeconds = PlaybackProgress.minimumResumeSeconds
    static let maxProgressEntries = 200
    /// Profile used when none is given (unit tests).
    nonisolated static let defaultProfileID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!

    public private(set) var myList: [MediaItem] = []
    private var progressByID: [String: PlaybackProgress] = [:] { didSet { resumable = nil } }
    /// `continueWatching()`, kept until the progress changes: Home reads it on every focus move.
    @ObservationIgnored private var resumable: [PlaybackProgress]?
    private var myListUpdatedAt: [String: Date] = [:]
    private var deletedMyListByID: [String: Date] = [:]
    private var deletedProgressByID: [String: Date] = [:]
    private var feedbackByID: [String: FeedbackEntry] = [:]
    private var withdrawnFeedbackByID: [String: Date] = [:]
    private var playbackChoices: [String: PlaybackChoice] = [:]
    /// A household watches a few hundred titles: the oldest choices are dropped beyond this.
    static let maxPlaybackChoices = 300
    public private(set) var profileID: UUID
    /// Incremented on local user mutations so cloud sync schedules a push for both list and progress edits.
    public private(set) var syncRevision: Int = 0

    private let defaults: UserDefaults
    private let now: () -> Date

    init(profileID: UUID = LibraryStore.defaultProfileID, defaults: UserDefaults = AppGroup.defaults,
                now: @escaping () -> Date = Date.init) {
        self.profileID = profileID
        self.defaults = defaults
        self.now = now
        load()
    }

    /// Switches to another profile's list and progress.
    public func switchProfile(to id: UUID) {
        guard id != profileID else { return }
        profileID = id
        load()
    }

    /// Forces a reload for `id` even when it is already the active profile (post-logout guest reset).
    public func adoptProfile(_ id: UUID) {
        profileID = id
        load()
    }

    /// Removes everything stored for a profile (used when the profile is deleted).
    nonisolated static func erase(profileID: UUID, from defaults: UserDefaults) {
        defaults.removeObject(forKey: StorageKey.myList(profileID))
        defaults.removeObject(forKey: StorageKey.progress(profileID))
        defaults.removeObject(forKey: StorageKey.myListTimestamps(profileID))
        defaults.removeObject(forKey: StorageKey.deletedMyList(profileID))
        defaults.removeObject(forKey: StorageKey.deletedProgress(profileID))
        defaults.removeObject(forKey: StorageKey.feedback(profileID))
        defaults.removeObject(forKey: StorageKey.withdrawnFeedback(profileID))
        defaults.removeObject(forKey: StorageKey.playbackChoices(profileID))
    }

    private func load() {
        myList = Self.decode([MediaItem].self, from: defaults, key: StorageKey.myList(profileID)) ?? []
        let entries = Self.decode([PlaybackProgress].self, from: defaults, key: StorageKey.progress(profileID)) ?? []
        progressByID = Dictionary(entries.map { ($0.id, $0) }, uniquingKeysWith: { $0.updatedAt > $1.updatedAt ? $0 : $1 })
        myListUpdatedAt = Self.decode([String: Date].self, from: defaults, key: StorageKey.myListTimestamps(profileID)) ?? [:]
        deletedMyListByID = Self.decode([String: Date].self, from: defaults, key: StorageKey.deletedMyList(profileID)) ?? [:]
        deletedProgressByID = Self.decode([String: Date].self, from: defaults, key: StorageKey.deletedProgress(profileID)) ?? [:]
        let feedback = Self.decode([FeedbackEntry].self, from: defaults, key: StorageKey.feedback(profileID)) ?? []
        feedbackByID = Dictionary(feedback.map { ($0.id, $0) }, uniquingKeysWith: { $0.updatedAt > $1.updatedAt ? $0 : $1 })
        withdrawnFeedbackByID = Self.decode([String: Date].self, from: defaults, key: StorageKey.withdrawnFeedback(profileID)) ?? [:]
        playbackChoices = Self.decode([String: PlaybackChoice].self, from: defaults, key: StorageKey.playbackChoices(profileID)) ?? [:]
    }

    // MARK: Playback choices (ADR 0041)

    public func playbackChoice(for videoID: String) -> PlaybackChoice? { playbackChoices[videoID] }

    /// Remembers the source or the tracks used for a title; stays on this device.
    public func rememberPlayback(for videoID: String, _ change: (inout PlaybackChoice) -> Void) {
        var choice = playbackChoices[videoID] ?? PlaybackChoice(updatedAt: now())
        change(&choice)
        choice.updatedAt = now()
        playbackChoices[videoID] = choice
        if playbackChoices.count > Self.maxPlaybackChoices {
            let oldest = playbackChoices.sorted { $0.value.updatedAt < $1.value.updatedAt }.prefix(playbackChoices.count - Self.maxPlaybackChoices)
            for (key, _) in oldest { playbackChoices.removeValue(forKey: key) }
        }
        persist(playbackChoices, key: StorageKey.playbackChoices(profileID))
    }

    // MARK: Feedback ("Pourrait vous plaire", ADR 0031)

    /// Liked and disliked titles of the active profile. Kept on this device: not part of cloud sync yet.
    public var feedbackEntries: [FeedbackEntry] { Array(feedbackByID.values) }

    public func feedback(for id: String) -> TitleFeedback? { feedbackByID[id]?.value }

    /// Changes whenever what the recommendations depend on changes: the profile, its progress or its opinions.
    public var tasteSignature: [String] {
        [profileID.uuidString, String(syncRevision)] + feedbackByID.values.map { "\($0.id)=\($0.value.rawValue)" }.sorted()
    }

    /// Records the opinion; giving the same one again withdraws it. `at`: when it was given elsewhere (an import).
    public func setFeedback(_ value: TitleFeedback, for item: MediaItem, at date: Date? = nil) {
        let timestamp = date ?? now()
        if feedbackByID[item.id]?.value == value {
            feedbackByID[item.id] = nil
            withdrawnFeedbackByID[item.id] = timestamp
        } else {
            feedbackByID[item.id] = FeedbackEntry(item: item, value: value, updatedAt: timestamp)
            withdrawnFeedbackByID.removeValue(forKey: item.id)
        }
        persistFeedback()
        syncRevision &+= 1
    }

    /// Opinions withdrawn on this screen and when, for account sync.
    public var withdrawnFeedbackEntries: [String: Date] { withdrawnFeedbackByID }

    /// Applies the account's opinions for this profile: for each title the newest write wins, a withdrawal included.
    public func mergeRemoteFeedback(_ remote: [RemoteFeedback]) {
        let merged = Self.mergedFeedback(entries: feedbackByID, withdrawn: withdrawnFeedbackByID, remote: remote)
        guard merged.entries != feedbackByID || merged.withdrawn != withdrawnFeedbackByID else { return }
        feedbackByID = merged.entries
        withdrawnFeedbackByID = merged.withdrawn
        persistFeedback()
    }

    nonisolated static func mergedFeedback(
        entries: [String: FeedbackEntry], withdrawn: [String: Date], remote: [RemoteFeedback]
    ) -> (entries: [String: FeedbackEntry], withdrawn: [String: Date]) {
        var entries = entries
        var withdrawn = withdrawn
        for row in remote {
            let local = max(entries[row.titleID]?.updatedAt ?? .distantPast, withdrawn[row.titleID] ?? .distantPast)
            guard row.updatedAt > local else { continue }
            if let value = row.value {
                // A remote opinion without its title cannot be shown in the row: keep the local state.
                guard let item = row.item ?? entries[row.titleID]?.item else { continue }
                entries[row.titleID] = FeedbackEntry(item: item, value: value, updatedAt: row.updatedAt)
                withdrawn.removeValue(forKey: row.titleID)
            } else {
                entries.removeValue(forKey: row.titleID)
                withdrawn[row.titleID] = row.updatedAt
            }
        }
        return (entries, withdrawn)
    }

    private func persistFeedback() {
        persist(Array(feedbackByID.values), key: StorageKey.feedback(profileID))
        persist(withdrawnFeedbackByID, key: StorageKey.withdrawnFeedback(profileID))
    }

    // MARK: My List

    public func isInMyList(_ id: String) -> Bool { myList.contains { $0.id == id } }

    public func isInMyList(anyOf ids: [String]) -> Bool {
        myList.contains { ids.contains($0.id) }
    }

    public func toggleMyList(_ item: MediaItem, aliases: [String] = []) {
        let allIDs = Set([item.id] + aliases)
        let timestamp = now()
        if myList.contains(where: { allIDs.contains($0.id) }) {
            let removedIDs = Set(myList.filter { allIDs.contains($0.id) }.map(\.id)).union(allIDs)
            myList.removeAll { allIDs.contains($0.id) }
            for id in removedIDs {
                myListUpdatedAt.removeValue(forKey: id)
                deletedMyListByID[id] = timestamp
            }
        } else {
            myList.insert(item, at: 0)
            myListUpdatedAt[item.id] = timestamp
            for id in allIDs {
                deletedMyListByID.removeValue(forKey: id)
            }
        }
        persist(myList, key: StorageKey.myList(profileID))
        persist(myListUpdatedAt, key: StorageKey.myListTimestamps(profileID))
        persist(deletedMyListByID, key: StorageKey.deletedMyList(profileID))
        syncRevision &+= 1
    }

    /// A title known to this profile (in its list or its history), for links coming from the Top Shelf.
    public func item(withID id: String) -> MediaItem? {
        myList.first { $0.id == id } ?? progressByID.values.first { $0.item.id == id }?.item
    }

    // MARK: Progress

    public func progress(for videoID: String) -> PlaybackProgress? { progressByID[videoID] }

    public func isWatched(_ videoID: String) -> Bool { progressByID[videoID]?.isFinished == true }

    // MARK: Episode numbering (ADR 0048)

    /// Moves progress saved under an episode's former id to its current one, keeping position and date. When the
    /// episode already has progress under its current id (another screen played it since), the more recent of the two
    /// wins. The former id gets a deletion record so other screens drop it too. Returns how many entries moved.
    @discardableResult
    public func adoptRenamedEpisodes(_ episodes: [VideoItem]) -> Int {
        let timestamp = now()
        var moved = 0
        for episode in episodes {
            guard let former = episode.formerID, let entry = progressByID[former] else { continue }
            if let current = progressByID[episode.id], current.updatedAt >= entry.updatedAt {
                // Already further along under the new id: only the old entry goes.
            } else {
                progressByID[episode.id] = PlaybackProgress(item: entry.item, video: episode, position: entry.position,
                                                            duration: entry.duration, updatedAt: entry.updatedAt)
            }
            progressByID.removeValue(forKey: former)
            deletedProgressByID[former] = timestamp
            deletedProgressByID.removeValue(forKey: episode.id)
            moved += 1
        }
        guard moved > 0 else { return 0 }
        persistProgress()
        persist(deletedProgressByID, key: StorageKey.deletedProgress(profileID))
        syncRevision &+= 1
        return moved
    }

    // MARK: « Déjà vu » (ADR 0045)

    /// Whether the title itself was finished or marked seen, under any of its ids (TMDB or IMDb).
    public func isSeen(anyOf titleIDs: [String]) -> Bool {
        titleIDs.contains { progressByID[$0].map { $0.video == nil && $0.isFinished } ?? false }
    }

    /// The calendar releases already watched, as `CalendarEntry.id`s: the films finished or marked seen, the episodes
    /// finished, by title, season and number since an episode's progress id depends on the add-on that played it.
    /// One pass over the progress, so a whole month of rows reads it at once.
    public func watchedReleaseIDs() -> Set<String> {
        Set(progressByID.values.lazy.filter(\.isFinished).map { progress in
            progress.video.map { "\(progress.item.id):\($0.season):\($0.episodeNumber)" } ?? "\(progress.item.id):movie"
        })
    }

    /// A title seen elsewhere: stored as a finished play of the title, so it syncs, leaves the suggestions and seeds
    /// them like a film watched to the end. Episode marks of a series are left as they are.
    /// `at`: when it was watched elsewhere (a Letterboxd diary date), so the suggestions weigh it by its real age.
    public func markSeen(_ item: MediaItem, at date: Date? = nil) {
        updateProgress(item: item, video: nil, position: 1, duration: 1, at: date)
    }

    /// Undoes `markSeen` (or a film watched to the end) for every id the title is known under.
    public func unmarkSeen(anyOf titleIDs: [String]) {
        let timestamp = now()
        let removed = titleIDs.filter { progressByID[$0]?.video == nil && progressByID[$0] != nil }
        guard !removed.isEmpty else { return }
        for id in removed {
            progressByID.removeValue(forKey: id)
            deletedProgressByID[id] = timestamp
        }
        persistProgress()
        persist(deletedProgressByID, key: StorageKey.deletedProgress(profileID))
        syncRevision &+= 1
    }

    /// Position to seek to when starting `videoID`, nil to start from the beginning.
    public func resumePosition(for videoID: String) -> Double? {
        guard let entry = progressByID[videoID], !entry.isFinished,
              entry.position >= Self.minimumResumeSeconds else { return nil }
        return entry.position
    }

    public func updateProgress(item: MediaItem, video: VideoItem?, position: Double, duration: Double, at date: Date? = nil) {
        guard position.isFinite, duration.isFinite, duration > 0 else { return }
        let entry = PlaybackProgress(item: item, video: video, position: position, duration: duration, updatedAt: date ?? now())
        progressByID[entry.id] = entry
        if deletedProgressByID.removeValue(forKey: entry.id) != nil {
            persist(deletedProgressByID, key: StorageKey.deletedProgress(profileID))
        }
        persistProgress()
        syncRevision &+= 1
    }

    /// Queues the next episode in "Reprendre la lecture" once the current one is finished.
    public func queueNextEpisode(item: MediaItem, next: VideoItem) {
        guard progressByID[next.id].map({ !$0.isFinished }) ?? true else { return }
        let existing = progressByID[next.id]
        progressByID[next.id] = PlaybackProgress(
            item: item, video: next,
            position: existing?.position ?? 0, duration: existing?.duration ?? 0, updatedAt: now()
        )
        if deletedProgressByID.removeValue(forKey: next.id) != nil {
            persist(deletedProgressByID, key: StorageKey.deletedProgress(profileID))
        }
        persistProgress()
        syncRevision &+= 1
    }

    /// Drops the resume points of a title (including a queued next episode) but keeps finished
    /// episodes, so "watched" marks survive and the title leaves "Reprendre la lecture".
    public func removeFromContinueWatching(titleID: String) {
        let timestamp = now()
        let removedIDs = progressByID.filter { $0.value.item.id == titleID && !$0.value.isFinished }.keys
        for videoID in removedIDs {
            deletedProgressByID[videoID] = timestamp
        }
        progressByID = progressByID.filter { $0.value.item.id != titleID || $0.value.isFinished }
        persistProgress()
        if !removedIDs.isEmpty {
            persist(deletedProgressByID, key: StorageKey.deletedProgress(profileID))
        }
        syncRevision &+= 1
    }

    /// Latest unfinished entry per title, newest first.
    public func continueWatching(type: MediaType? = nil) -> [PlaybackProgress] {
        // Read even when the answer is kept: this is what tells the views to follow the progress.
        let progress = progressByID
        let all = resumable ?? progress.values.resumable
        resumable = all
        return type == nil ? all : all.filter { $0.item.type == type }
    }

    /// All stored progress entries across all items.
    public var allProgress: [PlaybackProgress] {
        Array(progressByID.values)
    }

    /// Timestamp when `itemID` was added to My List locally (used by cloud sync).
    public func myListAddedAt(for itemID: String) -> Date? {
        myListUpdatedAt[itemID]
    }

    /// Tombstones of removed My List items for the active profile.
    public var deletedMyListEntries: [String: Date] { deletedMyListByID }

    /// Tombstones of removed Continue Watching entries for the active profile.
    public var deletedProgressEntries: [String: Date] { deletedProgressByID }

    /// Merges remote items and tombstones into myList without resurrecting deleted entries.
    public func mergeRemote(
        items: [MediaItem],
        remoteTimestamps: [String: Date] = [:],
        remoteDeletions: [String: Date] = [:]
    ) {
        var listChanged = false
        var timestampsChanged = false
        var deletionsChanged = false

        for (id, remoteDel) in remoteDeletions {
            let previousDel = deletedMyListByID[id] ?? .distantPast
            if remoteDel > previousDel {
                deletedMyListByID[id] = remoteDel
                deletionsChanged = true
            }
            let localAdded = myListUpdatedAt[id] ?? .distantPast
            if remoteDel > localAdded, myList.contains(where: { $0.id == id }) {
                myList.removeAll { $0.id == id }
                myListUpdatedAt.removeValue(forKey: id)
                listChanged = true
                timestampsChanged = true
            }
        }

        for item in items {
            let remoteAdded = remoteTimestamps[item.id] ?? .distantPast
            if let localDel = deletedMyListByID[item.id] {
                if remoteAdded > localDel {
                    deletedMyListByID.removeValue(forKey: item.id)
                    deletionsChanged = true
                } else {
                    continue
                }
            }

            if !myList.contains(where: { $0.id == item.id }) {
                myList.append(item)
                listChanged = true
                if remoteAdded > (myListUpdatedAt[item.id] ?? .distantPast) {
                    myListUpdatedAt[item.id] = remoteAdded
                    timestampsChanged = true
                }
            }
        }

        if listChanged {
            persist(myList, key: StorageKey.myList(profileID))
        }
        if timestampsChanged {
            persist(myListUpdatedAt, key: StorageKey.myListTimestamps(profileID))
        }
        if deletionsChanged {
            persist(deletedMyListByID, key: StorageKey.deletedMyList(profileID))
        }
    }

    /// Merges remote progress entries and tombstones, keeping the most recent state.
    public func mergeRemote(
        progress entries: [PlaybackProgress],
        remoteDeletions: [String: Date] = [:]
    ) {
        var progressChanged = false
        var deletionsChanged = false

        for (videoID, remoteDel) in remoteDeletions {
            let previousDel = deletedProgressByID[videoID] ?? .distantPast
            if remoteDel > previousDel {
                deletedProgressByID[videoID] = remoteDel
                deletionsChanged = true
            }
            if let existing = progressByID[videoID], !existing.isFinished, remoteDel > existing.updatedAt {
                progressByID.removeValue(forKey: videoID)
                progressChanged = true
            }
        }

        for entry in entries {
            if let localDel = deletedProgressByID[entry.id] {
                if entry.updatedAt > localDel {
                    deletedProgressByID.removeValue(forKey: entry.id)
                    deletionsChanged = true
                } else {
                    continue
                }
            }

            if let existing = progressByID[entry.id] {
                if entry.updatedAt > existing.updatedAt {
                    progressByID[entry.id] = entry
                    progressChanged = true
                }
            } else {
                progressByID[entry.id] = entry
                progressChanged = true
            }
        }

        if progressChanged {
            persistProgress()
        }
        if deletionsChanged {
            persist(deletedProgressByID, key: StorageKey.deletedProgress(profileID))
        }
    }

    /// The entry "Reprendre" should resume for a title, if any.
    public func resumeEntry(forTitle id: String, aliases: [String] = []) -> PlaybackProgress? {
        let allIDs = Set([id] + aliases)
        return continueWatching().first { allIDs.contains($0.item.id) }
    }

    /// The episode a series goes on with, read from its own episodes (whatever title id they were saved under): the last
    /// one played when unfinished, else the first one out after it not seen yet (else simply the one after it).
    /// Nil when nothing was played, or everything out has been: the caller starts from the first episode.
    public func nextUp(in episodes: [VideoItem]) -> VideoItem? {
        let regular = episodes.inWatchOrder.filter { $0.season != 0 }
        let played = regular.enumerated().compactMap { index, episode in progressByID[episode.id].map { (index, $0) } }
        guard let (index, last) = played.max(by: { $0.1.updatedAt < $1.1.updatedAt }) else { return nil }
        guard last.isFinished else { return regular[index] }
        let following = regular[(index + 1)...].filter { $0.hasAired() }
        return following.first { !isWatched($0.id) } ?? following.first
    }

    // MARK: Persistence

    /// Beyond the cap the oldest finished titles go first: a film left halfway outlives a binge or an import.
    private func persistProgress() {
        if progressByID.count > Self.maxProgressEntries {
            let inProgress = continueWatching()
            let resumableIDs = Set(inProgress.map(\.id))
            let others = progressByID.values.filter { !resumableIDs.contains($0.id) }.sorted { $0.updatedAt > $1.updatedAt }
            let kept = (inProgress + others).prefix(Self.maxProgressEntries)
            progressByID = Dictionary(uniqueKeysWithValues: kept.map { ($0.id, $0) })
        }
        persist(Array(progressByID.values), key: StorageKey.progress(profileID))
    }

    private func persist<T: Encodable>(_ value: T, key: String) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        defaults.set(data, forKey: key)
    }

    private static func decode<T: Decodable>(_ type: T.Type, from defaults: UserDefaults, key: String) -> T? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }
}
