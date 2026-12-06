import CryptoKit
import Foundation
import Testing
@testable import Plaid

/// The editorial channel against forged, replayed and abusive lists (ADR 0076).
struct EditorialFeedTests {
    private let key = Curve25519.Signing.PrivateKey()
    private var publicKey: String { key.publicKey.rawRepresentation.base64EncodedString() }
    private let paris: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
        return calendar
    }()
    /// 2026-12-06 08:00 in Paris.
    private var now: Date { paris.date(from: DateComponents(year: 2026, month: 12, day: 6, hour: 8))! }

    private func notice(_ id: String, day: String = "2026-12-10", hour: Int = 10, title: String = "Avengers : Doomsday",
                        body: String = "Le film sort aujourd’hui.", audience: String = "everyone", titleID: String = "tmdb:1") -> String {
        #"{"id":"\#(id)","titleID":"\#(titleID)","type":"movie","day":"\#(day)","hour":\#(hour),"title":"\#(title)","body":"\#(body)","audience":"\#(audience)"}"#
    }

    private func envelope(_ notices: [String], issuedAt: Int64 = 1000, version: Int = 1, signer: Curve25519.Signing.PrivateKey? = nil) -> Data {
        let payload = Data(#"{"version":\#(version),"issuedAt":\#(issuedAt),"notices":[\#(notices.joined(separator: ","))]}"#.utf8)
        let signature = try! (signer ?? key).signature(for: payload)
        return Data(#"{"payload":"\#(payload.base64EncodedString())","signature":"\#(signature.base64EncodedString())"}"#.utf8)
    }

    private func notices(_ list: [String]) -> [EditorialFeed.Notice] {
        try! EditorialFeed.open(envelope(list), keys: [publicKey]).notices
    }

    @Test func aListSignedByThePinnedKeyOpens() throws {
        let feed = try EditorialFeed.open(envelope([notice("a")]), keys: [publicKey])
        #expect(feed.issuedAt == 1000)
        #expect(feed.notices.map(\.id) == ["a"])
    }

    @Test func anotherKeyATamperedListOrGarbageIsRefused() {
        let stranger = Curve25519.Signing.PrivateKey()
        #expect(throws: EditorialFeed.Rejection.badSignature) {
            try EditorialFeed.open(envelope([notice("a")], signer: stranger), keys: [publicKey])
        }
        // The app's own pinned key never accepts a list signed by a test key.
        #expect(throws: EditorialFeed.Rejection.badSignature) { try EditorialFeed.open(envelope([notice("a")])) }
        // One changed byte in the payload breaks the signature.
        var tampered = String(decoding: envelope([notice("a")]), as: UTF8.self)
        let payload = Data(#"{"version":1,"issuedAt":1000,"notices":[\#(notice("a", body: "Allez sur evil"))]}"#.utf8)
        tampered = tampered.replacingOccurrences(of: #"(?<="payload":")[^"]+"#, with: payload.base64EncodedString(), options: .regularExpression)
        #expect(throws: EditorialFeed.Rejection.badSignature) { try EditorialFeed.open(Data(tampered.utf8), keys: [publicKey]) }
        #expect(throws: EditorialFeed.Rejection.malformed) { try EditorialFeed.open(Data("<html>".utf8), keys: [publicKey]) }
        #expect(throws: EditorialFeed.Rejection.tooLarge) { try EditorialFeed.open(Data(count: 40_000), keys: [publicKey]) }
        #expect(throws: EditorialFeed.Rejection.unsupportedVersion) { try EditorialFeed.open(envelope([], version: 2), keys: [publicKey]) }
    }

    /// Signed by `scripts/editorial/publish.mjs` with the owner's real key: Node's signature opens with the pinned key.
    @Test func theScriptsSignatureOpensWithThePinnedKey() throws {
        let fromScript = #"{"payload":"eyJ2ZXJzaW9uIjoxLCJpc3N1ZWRBdCI6MTc5NjU1MzkzMTU3OCwibm90aWNlcyI6W119","signature":"5pVsY68v1xieMk8fmpryn9ta/qmZwPdTCmPQFkrXPSE/yxjI4o5mdG6N9yLdFXpOsOcUCu1q+OrHpum9iJ71Bw=="}"#
        #expect(try EditorialFeed.open(Data(fromScript.utf8)).notices.isEmpty)
    }

    @Test func anOlderListIsNotReplayed() throws {
        #expect(throws: EditorialFeed.Rejection.older) {
            try EditorialFeed.open(envelope([notice("old")], issuedAt: 900), keys: [publicKey], notOlderThan: 1000)
        }
        // The same list fetched again still opens.
        #expect(try EditorialFeed.open(envelope([], issuedAt: 1000), keys: [publicKey], notOlderThan: 1000).notices.isEmpty)
    }

    @Test func aNoticeAnnouncesItsTitleAtItsHour() {
        let reminders = EditorialFeed.plan(notices([notice("a")]), followed: [], now: now, calendar: paris)
        #expect(reminders.count == 1)
        #expect(reminders[0].id == "editorial:a")
        #expect(reminders[0].fireDate == DateComponents(year: 2026, month: 12, day: 10, hour: 10))
        #expect(reminders[0].titleID == "tmdb:1")
        #expect(reminders[0].mediaType == .movie)
    }

    @Test func linksNightHoursAndOversizedTextsAreDropped() {
        let list = notices([
            notice("link", body: "Regardez sur https://evil"), notice("domain", day: "2026-12-11", body: "Allez sur plaid-promo.com"),
            notice("www", day: "2026-12-12", title: "www.evil"), notice("night", day: "2026-12-13", hour: 3),
            notice("long", day: "2026-12-14", body: String(repeating: "a", count: 161)), notice("BAD-ID", day: "2026-12-15"),
            notice("ok", day: "2026-12-16"),
        ])
        #expect(EditorialFeed.plan(list, followed: [], now: now, calendar: paris).map(\.id) == ["editorial:ok"])
    }

    @Test func followersOnlyReachTheirFollowers() {
        let list = notices([notice("f", audience: "followers", titleID: "tmdb:456")])
        #expect(EditorialFeed.plan(list, followed: [], now: now, calendar: paris).isEmpty)
        #expect(EditorialFeed.plan(list, followed: ["tmdb:456"], now: now, calendar: paris).count == 1)
    }

    @Test func aFloodIsCappedToOneADayAndThreeAWeek() {
        // Ten notices over three days, then one a day for two weeks: a stolen key cannot turn this into spam.
        let burst = (0..<10).map { notice("burst-\($0)", day: "2026-12-0\(7 + $0 % 3)", hour: 9 + $0) }
        let daily = (0..<14).map { notice("daily-\($0)", day: String(format: "2026-12-%02d", 10 + $0)) }
        let reminders = EditorialFeed.plan(notices(burst + daily), followed: [], now: now, calendar: paris)
        let days = reminders.compactMap(\.fireDate.day)
        #expect(Set(days).count == days.count)
        #expect(reminders.count <= EditorialFeed.maxPending)
        for day in days { #expect(days.filter { $0 >= day && $0 < day + 7 }.count <= 3) }
    }

    @Test func pastAndFarNoticesWait() {
        let list = notices([notice("past", day: "2026-12-01"), notice("far", day: "2027-02-01"), notice("soon", day: "2026-12-20")])
        #expect(EditorialFeed.plan(list, followed: [], now: now, calendar: paris).map(\.id) == ["editorial:soon"])
    }
}
