import Foundation
import Observation
import Security

/// Persists a list of secret strings. Extension URLs can embed personal API keys, so they never go to UserDefaults.
public protocol SecretStorage: Sendable {
    func load() -> [String]?
    @discardableResult func save(_ values: [String]) -> Bool
}

public struct KeychainSecretStorage: SecretStorage {
    private let service: String
    private let account: String

    public init(service: String = "com.h6245.plaid.extensions", account: String = "extension-urls") {
        self.service = service
        self.account = account
    }

    private var baseQuery: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    public func load() -> [String]? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return try? JSONDecoder().decode([String].self, from: data)
    }

    public func save(_ values: [String]) -> Bool {
        // Empty list: delete the item so a failed update cannot leave stale URLs behind.
        if values.isEmpty {
            let status = SecItemDelete(baseQuery as CFDictionary)
            return status == errSecSuccess || status == errSecItemNotFound
        }
        guard let data = try? JSONEncoder().encode(values) else { return false }
        let update = [kSecValueData as String: data]
        let status = SecItemUpdate(baseQuery as CFDictionary, update as CFDictionary)
        if status == errSecSuccess { return true }
        guard status == errSecItemNotFound else { return false }
        var insert = baseQuery
        insert[kSecValueData as String] = data
        insert[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        return SecItemAdd(insert as CFDictionary, nil) == errSecSuccess
    }
}

@MainActor
@Observable
public final class ExtensionStore {
    /// Read-only mirror of the account's extensions (ADR 0027): they are managed on the web portal.
    public private(set) var urls: [String]
    /// Extensions turned off for the current profile (still listed, skipped for playback).
    public private(set) var disabledURLs: Set<String>
    /// Who-is-watching: on/off is per profile; the list itself is household-wide.
    public private(set) var profileID: UUID

    private let storage: SecretStorage
    private let defaults: UserDefaults

    static let disabledByProfileKey = "extensions.disabledByProfile"
    static let downloadAllowlistKey = "extensions.downloadAllowlist"

    /// Extension prefixes whose streams may be saved offline (ADR 0037), set by the account.
    public private(set) var downloadAllowlist: [String]

    /// Household plan, shown in Settings.
    public var plan: PlaidPlan = .free

    /// Extensions queried for streams.
    public var activeURLs: [String] {
        urls.filter { !disabledURLs.contains($0) }
    }

    public init(
        storage: SecretStorage = KeychainSecretStorage(),
        defaults: UserDefaults = AppGroup.defaults,
        profileID: UUID = UUID()
    ) {
        self.storage = storage
        self.defaults = defaults
        self.profileID = profileID
        let loaded = Self.sanitized(storage.load() ?? [])
        self.urls = loaded
        self.disabledURLs = Self.loadDisabled(for: profileID, urls: loaded, defaults: defaults)
        self.downloadAllowlist = defaults.stringArray(forKey: Self.downloadAllowlistKey) ?? []
    }

    public func mirrorDownloadAllowlist(_ remote: [String]) {
        guard remote != downloadAllowlist else { return }
        downloadAllowlist = remote
        defaults.set(remote, forKey: Self.downloadAllowlistKey)
    }

    /// Whether this stream may be saved offline: it came from an allowed extension.
    public func allowsDownload(_ stream: StreamItem) -> Bool {
        Self.isAllowed(stream.extensionURL, by: downloadAllowlist)
    }

    /// At least one of the profile's extensions allows downloads: the "Télécharger" entries are worth showing.
    public var offersDownloads: Bool {
        activeURLs.contains { Self.isAllowed($0, by: downloadAllowlist) }
    }

    /// https only; the prefix matches whole path segments, so `/demo` does not allow `/demo2`.
    nonisolated static func isAllowed(_ extensionURL: String?, by allowlist: [String]) -> Bool {
        guard let extensionURL, let target = segmentKey(extensionURL) else { return false }
        return allowlist.contains { prefix in
            guard let base = segmentKey(prefix) else { return false }
            return target == base || target.hasPrefix(base + "/")
        }
    }

    private nonisolated static func segmentKey(_ raw: String) -> String? {
        guard let url = URL(string: cleanURL(raw)), url.scheme?.lowercased() == "https", let host = url.host?.lowercased() else { return nil }
        return host + url.path
    }

    /// Same pattern as `LibraryStore.switchProfile`: reload this profile's enable/disable set.
    public func switchProfile(to id: UUID) {
        guard id != profileID else { return }
        profileID = id
        disabledURLs = Self.loadDisabled(for: id, urls: urls, defaults: defaults)
    }

    /// Replaces the list with the account's: removals on the web portal reach the Apple TV too.
    public func mirror(_ remote: [String]) {
        let clean = Self.sanitized(remote)
        guard clean != urls else { return }
        urls = clean
        disabledURLs = disabledURLs.filter { clean.contains($0) }
        storage.save(urls)
        persistDisabled()
    }

    public func isEnabled(_ url: String) -> Bool {
        !disabledURLs.contains(Self.cleanURL(url))
    }

    public func toggle(_ url: String) {
        let clean = Self.cleanURL(url)
        guard urls.contains(clean) else { return }
        if disabledURLs.contains(clean) {
            disabledURLs.remove(clean)
        } else {
            disabledURLs.insert(clean)
        }
        persistDisabled()
    }

    /// Guest / post-logout baseline: no extension, Free plan.
    public func reset() {
        urls = []
        plan = .free
        disabledURLs = []
        downloadAllowlist = []
        defaults.removeObject(forKey: Self.downloadAllowlistKey)
        storage.save(urls)
        defaults.removeObject(forKey: Self.disabledByProfileKey)
    }

    /// Canonical http(s) bases, deduplicated.
    nonisolated static func sanitized(_ raw: [String]) -> [String] {
        var seen = Set<String>()
        return raw.map(cleanURL).filter { clean in
            guard let url = URL(string: clean), ["http", "https"].contains(url.scheme?.lowercased()),
                  url.host != nil else { return false }
            return seen.insert(clean).inserted
        }
    }

    /// Short label for Settings (never shows a key).
    public static func displayTitle(_ url: String) -> String {
        maskedDisplay(cleanURL(url))
    }

    private func persistDisabled() {
        var map = defaults.dictionary(forKey: Self.disabledByProfileKey) as? [String: [String]] ?? [:]
        map[profileID.uuidString] = Array(disabledURLs).sorted()
        defaults.set(map, forKey: Self.disabledByProfileKey)
    }

    private static func loadDisabled(for profileID: UUID, urls: [String], defaults: UserDefaults) -> Set<String> {
        let map = defaults.dictionary(forKey: disabledByProfileKey) as? [String: [String]] ?? [:]
        return Set((map[profileID.uuidString] ?? []).map(cleanURL).filter { urls.contains($0) })
    }

    /// Accepts a manifest URL or a base URL; returns the base URL without trailing slash.
    nonisolated static func cleanURL(_ raw: String) -> String {
        var base = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while base.hasSuffix("/") { base.removeLast() }
        if base.hasSuffix("/manifest.json") {
            base = String(base.dropLast("/manifest.json".count))
        }
        while base.hasSuffix("/") { base.removeLast() }
        return base
    }

    /// Host only, so keys embedded in the path are never displayed.
    public static func maskedDisplay(_ url: String) -> String {
        guard let host = URL(string: url)?.host else { return "Extension" }
        return URL(string: url)?.path.count ?? 0 > 1 ? "\(host)/••••" : host
    }
}
