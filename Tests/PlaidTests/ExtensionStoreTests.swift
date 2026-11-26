import Foundation
import Testing
@testable import Plaid

@MainActor
struct ExtensionStoreTests {
    private func makeStore(_ urls: [String]? = nil, defaults: UserDefaults = makeDefaults(), profile: UUID = UUID()) -> (ExtensionStore, InMemorySecretStorage) {
        let storage = InMemorySecretStorage(urls)
        return (ExtensionStore(storage: storage, profileStorage: InMemorySecretStorage(), defaults: defaults, profileID: profile), storage)
    }

    @Test func startsEmptyWhenStoreIsUnconfigured() {
        #expect(makeStore().0.urls.isEmpty)
    }

    @Test func mirrorReplacesListWithAccountExtensions() {
        let (store, storage) = makeStore(["https://old.io"])
        store.mirror(["https://a.io/manifest.json", "https://a.io", "javascript:alert(1)", "not a url", "https://b.io/"])
        #expect(store.urls == ["https://a.io", "https://b.io"])
        #expect(storage.values == ["https://a.io", "https://b.io"])
        store.mirror([])
        #expect(store.urls.isEmpty)
    }

    @Test func mirrorDropsDisabledStateOfRemovedExtensions() {
        let (store, _) = makeStore(["https://a.io", "https://b.io"])
        store.toggle("https://a.io")
        store.toggle("https://b.io")
        store.mirror(["https://b.io"])
        #expect(store.disabledURLs == ["https://b.io"])
    }

    @Test func resetClearsExtensionsAndPlan() {
        let (store, storage) = makeStore(["https://a.io"])
        store.plan = .ultra
        store.reset()
        #expect(store.urls.isEmpty)
        #expect(store.plan == .free)
        #expect(storage.values == [])
    }

    @Test func inMemorySaveEmptyReplacesPreviousUrls() {
        let storage = InMemorySecretStorage(["https://old.io"])
        #expect(storage.save([]))
        #expect(storage.load() == [])
    }

    @Test func downloadsFollowTheAccountAllowlistByWholePathSegment() {
        let allow = ["https://plaid-tv.pages.dev/demo"]
        #expect(ExtensionStore.isAllowed("https://plaid-tv.pages.dev/demo", by: allow))
        #expect(ExtensionStore.isAllowed("https://PLAID-TV.pages.dev/demo/manifest.json", by: allow))
        #expect(ExtensionStore.isAllowed("https://plaid-tv.pages.dev/demo/sub", by: allow))
        #expect(!ExtensionStore.isAllowed("https://plaid-tv.pages.dev/demo2", by: allow))
        #expect(!ExtensionStore.isAllowed("http://plaid-tv.pages.dev/demo", by: allow))
        #expect(!ExtensionStore.isAllowed("https://evil.example/demo", by: allow))
        #expect(!ExtensionStore.isAllowed(nil, by: allow))
        #expect(!ExtensionStore.isAllowed("https://plaid-tv.pages.dev/demo", by: []))
    }

    @Test func offersDownloadsOnlyWhenAnActiveExtensionIsAllowed() {
        let (store, _) = makeStore(["https://plaid-tv.pages.dev/demo", "https://other.example/x"])
        #expect(!store.offersDownloads)
        store.mirrorDownloadAllowlist(["https://plaid-tv.pages.dev/demo"])
        #expect(store.offersDownloads)
        #expect(store.allowsDownload(StreamItem(url: "https://cdn/x.mkv", extensionURL: "https://plaid-tv.pages.dev/demo")))
        #expect(!store.allowsDownload(StreamItem(url: "https://cdn/y.mkv", extensionURL: "https://other.example/x")))
        store.toggle("https://plaid-tv.pages.dev/demo")
        #expect(!store.offersDownloads)
        store.reset()
        #expect(store.downloadAllowlist.isEmpty)
    }

    @Test func cleanURLNormalisesManifestLinks() {
        #expect(ExtensionStore.cleanURL("  https://a.io/key/manifest.json/ ") == "https://a.io/key")
    }

    @Test func maskedDisplayHidesPath() {
        #expect(ExtensionStore.maskedDisplay("https://streams.example/SECRET") == "streams.example/••••")
        #expect(ExtensionStore.maskedDisplay("https://a.io") == "a.io")
    }

    @Test func toggleIsPersistedPerProfile() {
        let defaults = makeDefaults()
        let a = UUID(), b = UUID()
        let (store, storage) = makeStore(["https://a.io", "https://b.io"], defaults: defaults, profile: a)
        store.toggle("https://a.io")
        #expect(!store.isEnabled("https://a.io"))
        #expect(store.activeURLs == ["https://b.io"])
        store.switchProfile(to: b)
        #expect(store.isEnabled("https://a.io"))
        store.switchProfile(to: a)
        #expect(!store.isEnabled("https://a.io"))
        let reloaded = ExtensionStore(storage: storage, profileStorage: InMemorySecretStorage(), defaults: defaults, profileID: a)
        #expect(!reloaded.isEnabled("https://a.io"))
    }

    /// Someone watching elsewhere brings their own provider account: their profile uses only its own list.
    @Test func aProfileWithItsOwnListUsesOnlyItAndOthersKeepTheHouseholds() {
        let lea = UUID(), max = UUID()
        let own = InMemorySecretStorage()
        let defaults = makeDefaults()
        let store = ExtensionStore(storage: InMemorySecretStorage(), profileStorage: own, defaults: defaults, profileID: max)
        store.mirror(["https://household.io"], byProfile: [lea.uuidString.lowercased(): ["https://lea.io/key/manifest.json"]])
        #expect(store.activeURLs == ["https://household.io"])
        store.switchProfile(to: lea)
        #expect(store.activeURLs == ["https://lea.io/key"])

        let reloaded = ExtensionStore(storage: InMemorySecretStorage(["https://household.io"]), profileStorage: own, defaults: defaults, profileID: lea)
        #expect(reloaded.urls == ["https://lea.io/key"], "the own list survives a relaunch")

        store.mirror(["https://household.io"])
        #expect(store.activeURLs == ["https://household.io"], "an own list removed on the portal falls back to the household's")
    }
}
