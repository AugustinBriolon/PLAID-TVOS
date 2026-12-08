import Foundation
import Testing
@testable import Plaid

struct PushDeltaTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func firstPushAnotherAccountAndAWeekLaterAreFull() {
        let delta = PushDelta(account: "a", fingerprints: [:], lastFullPushAt: now)
        #expect(PushDelta?.none?.isFullPushDue(for: "a", now: now) ?? true)
        #expect(!delta.isFullPushDue(for: "a", now: now.addingTimeInterval(60)))
        #expect(delta.isFullPushDue(for: "b", now: now.addingTimeInterval(60)))
        #expect(delta.isFullPushDue(for: "a", now: now.addingTimeInterval(PushDelta.fullPushInterval)))
    }

    @Test func onlyChangedRowsAreDetected() {
        let row: [String: Any] = ["videoId": "tt1", "position": 10, "updatedAtMs": 1000]
        let sent = PushDelta(account: "a", fingerprints: ["progress|p|tt1": PushDelta.fingerprint(of: row)], lastFullPushAt: now)
        #expect(!sent.hasChanged(key: "progress|p|tt1", fingerprint: PushDelta.fingerprint(of: row)))
        var moved = row
        moved["position"] = 20
        #expect(sent.hasChanged(key: "progress|p|tt1", fingerprint: PushDelta.fingerprint(of: moved)))
        #expect(sent.hasChanged(key: "progress|p|tt2", fingerprint: PushDelta.fingerprint(of: row)))
    }

    @Test func fingerprintIgnoresKeyOrder() {
        #expect(PushDelta.fingerprint(of: ["a": 1, "b": "x"]) == PushDelta.fingerprint(of: ["b": "x", "a": 1]))
    }

    @Test func recordingKeepsTheFullPushDateUnlessThisPushWasFull() {
        let delta = PushDelta(account: "a", fingerprints: ["old": "1"], lastFullPushAt: now)
        let later = now.addingTimeInterval(3600)
        let partial = delta.recording(current: ["k": "2"], for: "a", full: false, at: later)
        #expect(partial == PushDelta(account: "a", fingerprints: ["k": "2"], lastFullPushAt: now))
        #expect(delta.recording(current: [:], for: "a", full: true, at: later).lastFullPushAt == later)
        #expect(delta.recording(current: [:], for: "b", full: false, at: later).lastFullPushAt == nil)
    }

    @Test func roundTripsThroughDefaults() throws {
        let defaults = try #require(UserDefaults(suiteName: "PushDeltaTests.\(UUID().uuidString)"))
        let delta = PushDelta(account: "a", fingerprints: ["k": "v"], lastFullPushAt: now)
        delta.save(to: defaults)
        #expect(PushDelta.load(from: defaults) == delta)
    }

    /// The request budget of an open app (ADR 0063): these two rules are what keeps it low.
    @Test func progressIsSentOnceAMinuteWhilePlayingAndEditsAfterThreeSeconds() {
        #expect(CloudSyncEngine.pushDelay(duringPlayback: false, sinceLastPush: 0) == 3)
        #expect(CloudSyncEngine.pushDelay(duringPlayback: true, sinceLastPush: 10) == 50)
        #expect(CloudSyncEngine.pushDelay(duringPlayback: true, sinceLastPush: 600) == 3)
    }

    /// Capabilities n°6: back in the foreground the app reads the account again, at most once a minute.
    @Test func aForegroundSyncWaitsAMinuteAfterTheLastOne() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        #expect(CloudSyncEngine.isStale(lastSync: nil, now: now))
        #expect(!CloudSyncEngine.isStale(lastSync: now.addingTimeInterval(-59), now: now))
        #expect(CloudSyncEngine.isStale(lastSync: now.addingTimeInterval(-60), now: now))
        #expect(CloudSyncEngine.isStale(lastSync: now.addingTimeInterval(-86_400), now: now))
    }

    @Test func theAccountIsReloadedOnlyWhenItsStampChanges() {
        #expect(CloudSyncEngine.shouldReloadAccount(stamp: "a", last: nil, sinceLastReload: 0), "first pulse")
        #expect(!CloudSyncEngine.shouldReloadAccount(stamp: "a", last: "a", sinceLastReload: 3600))
        #expect(CloudSyncEngine.shouldReloadAccount(stamp: "b", last: "a", sinceLastReload: 1))
        // No answer (offline, older server): fall back to a reload every five minutes.
        #expect(!CloudSyncEngine.shouldReloadAccount(stamp: nil, last: "a", sinceLastReload: 60))
        #expect(CloudSyncEngine.shouldReloadAccount(stamp: nil, last: "a", sinceLastReload: 301))
    }
}
