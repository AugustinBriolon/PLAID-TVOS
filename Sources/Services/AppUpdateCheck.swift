import Foundation
import StoreKit

/// Tells the iPhone app when the App Store sells a newer build (ADR 0078). It asks Apple, not the backend: nothing to set
/// by hand, and never a prompt for a build that is still in review.
public enum AppUpdateCheck {
    public static let appStoreURL = URL(string: "https://apps.apple.com/app/id6834354595")!
    public static let lastPromptKey = "plaid.updatePrompt.lastShownAt"
    /// At most one prompt a day: « Plus tard » must be respected.
    static let promptInterval: TimeInterval = 24 * 3600

    /// "1.10" is newer than "1.9"; missing parts count as 0.
    public static func isOlder(_ current: String, than latest: String) -> Bool {
        let a = current.split(separator: ".").map { Int($0) ?? 0 }
        let b = latest.split(separator: ".").map { Int($0) ?? 0 }
        for index in 0..<max(a.count, b.count) {
            let mine = index < a.count ? a[index] : 0
            let theirs = index < b.count ? b[index] : 0
            if mine != theirs { return mine < theirs }
        }
        return false
    }

    public static func shouldPrompt(current: String, storeVersion: String?, lastPromptAt: Date?, now: Date) -> Bool {
        guard let storeVersion, isOlder(current, than: storeVersion) else { return false }
        return mayPrompt(lastPromptAt: lastPromptAt, now: now)
    }

    /// False within a day of the last prompt, so the caller can skip asking Apple at all.
    public static func mayPrompt(lastPromptAt: Date?, now: Date) -> Bool {
        guard let lastPromptAt else { return true }
        return now.timeIntervalSince(lastPromptAt) >= promptInterval
    }

    /// Only App Store installs prompt: on a TestFlight build « Mettre à jour » would swap the tester's build for the
    /// store one, and Xcode builds have no store version to compare with. Unknown (no receipt yet) counts as not.
    public static func isAppStoreBuild() async -> Bool {
        guard case .verified(let transaction)? = try? await AppTransaction.shared else { return false }
        return transaction.environment == .production
    }

    /// The version on sale in the device's storefront, or nil (offline, or not sold there).
    public static func storeVersion(region: String, session: URLSession = .shared) async -> String? {
        guard let url = URL(string: "https://itunes.apple.com/lookup?id=6834354595&country=\(region)"),
              let (data, _) = try? await session.data(from: url) else { return nil }
        return parseVersion(data)
    }

    static func parseVersion(_ data: Data) -> String? {
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let results = json?["results"] as? [[String: Any]]
        return results?.first?["version"] as? String
    }
}
