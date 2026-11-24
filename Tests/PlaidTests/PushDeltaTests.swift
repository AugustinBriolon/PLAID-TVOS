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
}
