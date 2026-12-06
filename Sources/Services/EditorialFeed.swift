import CryptoKit
import Foundation

/// Plaid's editorial notices (ADR 0076): an event film, a popular series, announced as a local notification to viewers
/// who opted in. The list is signed offline with the owner's key; the app trusts only these public keys, so the server,
/// its database or a network position cannot make it announce anything. Even a signed list is held to the rules below,
/// which bound what a stolen key could do: no links, daytime only, at most one a day and three a week.
public enum EditorialFeed {
    /// Raw Ed25519 public keys, base64 (`scripts/editorial/publish.mjs keygen`). A second key allows a rotation.
    public static let trustedKeys = ["E2ChhRFxtNgdlVTcMjV7ATS/xXWfeZQ/FI3z8YQsmv8="]
    public static let idPrefix = "editorial:"
    public static let maxBytes = 32 * 1024
    public static let maxPending = 8
    public static let maxPerWeek = 3
    public static let hours = 9...21
    public static let horizonDays = 30

    public struct Notice: Codable, Equatable, Sendable {
        public enum Audience: String, Codable, Sendable { case everyone, followers }
        public let id: String
        public let titleID: String
        public let type: MediaType
        public let day: String
        public let hour: Int
        public let title: String
        public let body: String
        public let audience: Audience
    }

    public struct Feed: Equatable, Sendable {
        public let issuedAt: Int64
        public let notices: [Notice]
    }

    public enum Rejection: Error, Equatable { case tooLarge, malformed, badSignature, unsupportedVersion, older }

    private struct Envelope: Decodable { let payload: String; let signature: String }
    private struct Payload: Decodable { let version: Int; let issuedAt: Int64; let notices: [Notice] }

    /// The feed in `data` if one of `keys` signed it and it is not older than the last one accepted (a replayed
    /// older list could bring back a withdrawn notice).
    public static func open(_ data: Data, keys: [String] = trustedKeys, notOlderThan lastIssuedAt: Int64 = 0) throws -> Feed {
        guard data.count <= maxBytes else { throw Rejection.tooLarge }
        guard let envelope = try? JSONDecoder().decode(Envelope.self, from: data),
              let payload = Data(base64Encoded: envelope.payload),
              let signature = Data(base64Encoded: envelope.signature) else { throw Rejection.malformed }
        let signed = keys.contains { key in
            guard let raw = Data(base64Encoded: key),
                  let publicKey = try? Curve25519.Signing.PublicKey(rawRepresentation: raw) else { return false }
            return publicKey.isValidSignature(signature, for: payload)
        }
        guard signed else { throw Rejection.badSignature }
        guard let content = try? JSONDecoder().decode(Payload.self, from: payload) else { throw Rejection.malformed }
        guard content.version == 1 else { throw Rejection.unsupportedVersion }
        guard content.issuedAt >= lastIssuedAt else { throw Rejection.older }
        return Feed(issuedAt: content.issuedAt, notices: content.notices)
    }

    /// The notices this viewer gets, as reminders: well formed, for everyone or a title they follow, in the next
    /// 30 days, never two on one day nor more than three in seven days, eight at most.
    public static func plan(_ notices: [Notice], followed: Set<String>, now: Date, calendar: Calendar = .current) -> [Reminder] {
        let horizon = now.addingTimeInterval(TimeInterval(horizonDays * 86_400))
        let candidates = notices
            .filter { isWellFormed($0) && ($0.audience == .everyone || followed.contains($0.titleID)) }
            .compactMap { notice -> (Date, Notice, DateComponents)? in
                guard let day = ReleaseCalendar.parseDay(notice.day) else { return nil }
                var parts = Calendar.utc.dateComponents([.year, .month, .day], from: day)
                parts.hour = notice.hour
                guard let fire = calendar.date(from: parts), fire > now, fire <= horizon else { return nil }
                return (fire, notice, parts)
            }
            .sorted { ($0.0, $0.1.id) < ($1.0, $1.1.id) }
        var kept: [(Date, Reminder)] = []
        for (fire, notice, parts) in candidates where kept.count < maxPending {
            let sameDay = kept.contains { calendar.isDate($0.0, inSameDayAs: fire) }
            let lastWeek = kept.filter { fire.timeIntervalSince($0.0) < 7 * 86_400 }.count
            guard !sameDay, lastWeek < maxPerWeek else { continue }
            kept.append((fire, Reminder(id: idPrefix + notice.id, title: notice.title, body: notice.body, fireDate: parts,
                                        titleID: notice.titleID, titleName: notice.title, mediaType: notice.type, season: nil)))
        }
        return kept.map(\.1)
    }

    /// Same rules as the publishing script and the Worker: a notice that breaks one is dropped, the others stay.
    static func isWellFormed(_ notice: Notice) -> Bool {
        notice.id.range(of: #"^[a-z0-9-]{1,40}$"#, options: .regularExpression) != nil
            && notice.titleID.range(of: #"^tmdb:\d{1,9}$"#, options: .regularExpression) != nil
            && hours.contains(notice.hour)
            && isPlainText(notice.title, max: 60) && isPlainText(notice.body, max: 160)
    }

    /// Short, and no link or address: a notification must never send the viewer anywhere but a title page.
    private static func isPlainText(_ text: String, max: Int) -> Bool {
        let link = #"://|www\.|\b[a-z0-9-]+\.(com|fr|net|org|io|app|ly|co|me|tv|gg|xyz)\b"#
        return !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && text.count <= max
            && text.range(of: link, options: [.regularExpression, .caseInsensitive]) == nil
    }
}
