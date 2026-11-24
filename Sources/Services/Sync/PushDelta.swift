import CryptoKit
import Foundation

/// What the last successful sync push sent, so the next push carries only rows that changed (ADR 0053).
/// A full push still goes out weekly, so a server restored from a backup gets every row back.
struct PushDelta: Codable, Equatable {
    static let fullPushInterval: TimeInterval = 7 * 24 * 60 * 60

    /// The account the fingerprints were sent to: another account starts from a full push.
    var account: String
    /// Row key → fingerprint of the row at the last successful push.
    var fingerprints: [String: String] = [:]
    var lastFullPushAt: Date?

    func isFullPushDue(for account: String, now: Date) -> Bool {
        guard account == self.account, let last = lastFullPushAt else { return true }
        return now.timeIntervalSince(last) >= Self.fullPushInterval
    }

    func hasChanged(key: String, fingerprint: String) -> Bool {
        fingerprints[key] != fingerprint
    }

    /// The state after a successful push. `current` holds every local row, sent or not.
    func recording(current: [String: String], for account: String, full: Bool, at now: Date) -> PushDelta {
        let carriedFullPush = account == self.account ? lastFullPushAt : nil
        return PushDelta(account: account, fingerprints: current, lastFullPushAt: full ? now : carriedFullPush)
    }

    /// Stable across launches: keys are sorted before hashing.
    static func fingerprint(of row: [String: Any]) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: row, options: [.sortedKeys])) ?? Data()
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func load(from defaults: UserDefaults) -> PushDelta? {
        defaults.data(forKey: StorageKey.pushDelta).flatMap { try? JSONDecoder().decode(PushDelta.self, from: $0) }
    }

    func save(to defaults: UserDefaults) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: StorageKey.pushDelta) }
    }
}
