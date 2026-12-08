import Foundation
import Testing
@testable import Plaid

struct AppUpdateCheckTests {
    @Test func comparesVersionsPartByPart() {
        #expect(AppUpdateCheck.isOlder("1.9", than: "1.10"))
        #expect(AppUpdateCheck.isOlder("1.3", than: "1.3.1"))
        #expect(!AppUpdateCheck.isOlder("1.3", than: "1.3.0"))
        #expect(!AppUpdateCheck.isOlder("1.4", than: "1.3"))
        #expect(!AppUpdateCheck.isOlder("1.5", than: "1.5"))
    }

    @Test func promptsOnlyForANewerStoreVersionAndAtMostOnceADay() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        #expect(AppUpdateCheck.shouldPrompt(current: "1.3", storeVersion: "1.4", lastPromptAt: nil, now: now))
        #expect(!AppUpdateCheck.shouldPrompt(current: "1.4", storeVersion: "1.4", lastPromptAt: nil, now: now))
        #expect(!AppUpdateCheck.shouldPrompt(current: "1.5", storeVersion: "1.4", lastPromptAt: nil, now: now), "a build ahead of the store, in TestFlight")
        #expect(!AppUpdateCheck.shouldPrompt(current: "1.3", storeVersion: nil, lastPromptAt: nil, now: now), "offline")
        #expect(!AppUpdateCheck.shouldPrompt(current: "1.3", storeVersion: "1.4", lastPromptAt: now.addingTimeInterval(-3600), now: now))
        #expect(AppUpdateCheck.shouldPrompt(current: "1.3", storeVersion: "1.4", lastPromptAt: now.addingTimeInterval(-25 * 3600), now: now))
    }

    @Test func readsTheVersionFromTheLookupAnswer() {
        let answer = Data(#"{"resultCount":1,"results":[{"version":"1.4","kind":"software"}]}"#.utf8)
        #expect(AppUpdateCheck.parseVersion(answer) == "1.4")
        #expect(AppUpdateCheck.parseVersion(Data(#"{"resultCount":0,"results":[]}"#.utf8)) == nil)
        #expect(AppUpdateCheck.parseVersion(Data("not json".utf8)) == nil)
    }

    @Test func versionHeaderNamesThePlatformAndTheBuild() {
        #expect(DeviceIdentity.appVersionHeader.hasPrefix("tvos "))
        #expect(DeviceIdentity.appVersionHeader.hasSuffix(")"))
    }
}
