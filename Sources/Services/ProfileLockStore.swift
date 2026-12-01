import CryptoKit
import Foundation
import Observation
import Security

/// A profile's four-digit code, so a child cannot open a parent's profile (Stremio-style profile lock).
/// Kept in this device's Keychain as a salted SHA-256, never in the profile itself: it is not synced and a
/// profile without a code is untouched.
@MainActor
@Observable
public final class ProfileLockStore {
    public static let codeLength = 4
    /// Back in the app after this long, a locked profile asks for its code again.
    public static let relockAfter: TimeInterval = 10 * 60

    private let storage: SecretStorage
    /// « <profile id> <salt> <hash> » entries.
    private var entries: [String: (salt: String, hash: String)]
    /// Profiles unlocked since the app came to the front.
    public private(set) var unlocked: Set<UUID> = []

    public init(storage: SecretStorage = KeychainSecretStorage(service: "com.h6245.plaid.profiles", account: "profile-codes")) {
        self.storage = storage
        var entries: [String: (salt: String, hash: String)] = [:]
        for line in storage.load() ?? [] {
            let parts = line.split(separator: " ").map(String.init)
            if parts.count == 3 { entries[parts[0]] = (parts[1], parts[2]) }
        }
        self.entries = entries
    }

    public func isLocked(_ id: UUID) -> Bool { entries[id.uuidString.lowercased()] != nil }

    /// Whether opening this profile needs its code now.
    public func needsCode(_ id: UUID) -> Bool { isLocked(id) && !unlocked.contains(id) }

    public static func isValidCode(_ code: String) -> Bool {
        code.count == codeLength && code.allSatisfy(\.isASCIIDigit)
    }

    /// Sets or replaces the code; false when it is not four digits or the Keychain refused it.
    @discardableResult
    public func setCode(_ code: String, for id: UUID) -> Bool {
        guard Self.isValidCode(code) else { return false }
        let salt = UUID().uuidString
        var next = entries
        next[id.uuidString.lowercased()] = (salt, Self.hash(code, salt: salt))
        guard persist(next) else { return false }
        entries = next
        unlocked.insert(id)
        return true
    }

    @discardableResult
    public func removeCode(for id: UUID) -> Bool {
        var next = entries
        next[id.uuidString.lowercased()] = nil
        guard persist(next) else { return false }
        entries = next
        return true
    }

    /// Checks the code and, when right, keeps the profile open until the next relock.
    public func unlock(_ id: UUID, code: String) -> Bool {
        guard let entry = entries[id.uuidString.lowercased()] else { return true }
        guard Self.hash(code, salt: entry.salt) == entry.hash else { return false }
        unlocked.insert(id)
        return true
    }

    /// Back in front after `relockAfter`: every profile asks for its code again.
    public func appBecameActive(after background: TimeInterval) {
        if background >= Self.relockAfter { unlocked = [] }
    }

    private func persist(_ entries: [String: (salt: String, hash: String)]) -> Bool {
        storage.save(entries.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value.salt) \($0.value.hash)" })
    }

    private static func hash(_ code: String, salt: String) -> String {
        SHA256.hash(data: Data("\(salt):\(code)".utf8)).map { String(format: "%02x", $0) }.joined()
    }
}


/// A locked profile to open with its code, and what opening it does.
public struct CodeRequest: Identifiable {
    public let profile: Profile
    public let then: () -> Void
    public var id: UUID { profile.id }
}

private extension Character {
    var isASCIIDigit: Bool { ("0"..."9").contains(self) }
}
