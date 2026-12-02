import Foundation

/// Storage shared by the app and the Top Shelf extension (ADR 0015). Compiled into both targets.
public enum AppGroup {
    public static let id = "group.com.h6245.plaid"

    /// Falls back to the standard defaults when the group is unavailable (unit tests, unsigned builds).
    public static var defaults: UserDefaults { UserDefaults(suiteName: id) ?? .standard }
}

/// UserDefaults keys. Library data is namespaced by profile so each profile has its own list and progress.
public enum StorageKey {
    public static let profiles = "profiles.v1"
    public static let activeProfile = "profiles.active.v1"
    /// Profiles deleted on this device, with the deletion date, until the account has been told (ADR 0023).
    public static let deletedProfiles = "profiles.deleted.v1"
    /// True while the only profile is the one created at first launch and nobody has used it yet.
    public static let untouchedDefaultProfile = "profiles.untouchedDefault.v1"
    /// Fingerprints of the rows the last sync push sent (ADR 0053).
    public static let pushDelta = "sync.pushDelta.v1"
    /// How many times the calendar showed its « turn your finger » hint (ADR 0069): three, then never again.
    public static let calendarRingHints = "calendar.ringHints.v1"

    public static func myList(_ profileID: UUID) -> String { "library.\(profileID.uuidString).myList.v1" }
    public static func progress(_ profileID: UUID) -> String { "library.\(profileID.uuidString).progress.v1" }
    public static func myListTimestamps(_ profileID: UUID) -> String { "library.\(profileID.uuidString).myListTimestamps.v1" }
    public static func deletedMyList(_ profileID: UUID) -> String { "library.\(profileID.uuidString).deletedMyList.v1" }
    public static func deletedProgress(_ profileID: UUID) -> String { "library.\(profileID.uuidString).deletedProgress.v1" }
    /// Liked and disliked titles of a profile (ADR 0031).
    public static func feedback(_ profileID: UUID) -> String { "library.\(profileID.uuidString).feedback.v1" }
    /// When each withdrawn opinion was withdrawn, so the withdrawal reaches the other screens (ADR 0040).
    public static func withdrawnFeedback(_ profileID: UUID) -> String { "library.\(profileID.uuidString).withdrawnFeedback.v1" }

    /// When each title of the library comes out, as TMDB said it last (release calendar). Not synced: TMDB is the source.
    public static func releases(_ profileID: UUID) -> String { "library.\(profileID.uuidString).releases.v1" }

    /// The source and tracks a profile last used for each title (ADR 0041).
    public static func playbackChoices(_ profileID: UUID) -> String { "library.\(profileID.uuidString).playbackChoices.v1" }

    /// Keys used before profiles existed (ADR 0004), stored in the standard defaults.
    public static let legacyMyList = "library.myList.v1"
    public static let legacyProgress = "library.progress.v1"
}
