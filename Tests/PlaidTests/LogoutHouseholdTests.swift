import Foundation
import Testing
@testable import Plaid

@MainActor
struct LogoutHouseholdTests {
    @Test func clearLocalHouseholdResetsProfilesExtensionsAndLibrary() throws {
        let defaults = makeDefaults()
        let profiles = ProfileStore(defaults: defaults)
        profiles.plan = .ultra
        let lea = try profiles.create(name: "Léa")
        let library = LibraryStore(profileID: profiles.activeID, defaults: defaults)
        library.toggleMyList(movie("tt1"))
        library.switchProfile(to: lea.id)
        library.toggleMyList(movie("tt2"))

        let extensionStorage = InMemorySecretStorage([])
        let extensions = ExtensionStore(storage: extensionStorage, profileStorage: InMemorySecretStorage())
        extensions.plan = .ultra
        extensions.mirror(["https://streams.test"])

        let auth = AuthService()
        let engine = CloudSyncEngine(
            auth: auth,
            profiles: profiles,
            library: library,
            extensions: extensions,
            defaults: defaults
        )
        defaults.set(Date(), forKey: "plaid.lastSyncDate")

        engine.clearLocalHousehold()

        #expect(profiles.profiles.map(\.name) == ["Profil 1"])
        #expect(profiles.isUntouchedDefault)
        #expect(profiles.plan == .free)
        #expect(extensions.urls.isEmpty)
        #expect(extensions.plan == .free)
        #expect(extensionStorage.values == [])
        #expect(library.myList.isEmpty)
        #expect(library.profileID == profiles.activeID)
        #expect(engine.lastSyncDate == nil)
        #expect(defaults.object(forKey: "plaid.lastSyncDate") == nil)
    }
}
