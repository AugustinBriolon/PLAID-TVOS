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

        let auth = AuthService(credentials: InMemoryCredentialStorage())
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

    @Test func continuingWithoutAccountAfterARevokeStartsFromABlankProfile() throws {
        let (engine, profiles, library, auth) = try household()
        auth.handleRevokedSession()

        engine.continueWithoutAccount()

        #expect(profiles.profiles.map(\.name) == ["Profil 1"])
        #expect(library.myList.isEmpty)
        #expect(!auth.wasSignedOutRemotely)
        #expect(!auth.showsWelcome)
    }

    @Test func continuingWithoutAccountWithoutARevokeKeepsTheProfiles() throws {
        let (engine, profiles, library, auth) = try household()
        auth.dismissWelcome() // never signed out by an account

        engine.continueWithoutAccount()

        #expect(profiles.profiles.map(\.name).contains("Léa"))
        #expect(!library.myList.isEmpty)
    }

    @Test func signingInToAnotherAccountAfterARevokeStartsFromABlankProfile() throws {
        let (engine, profiles, library, auth) = try household()
        auth.setAuthenticated(token: "old", email: "old@example.com")
        auth.handleRevokedSession()

        auth.setAuthenticated(token: "new", email: "new@example.com")

        #expect(profiles.profiles.map(\.name) == ["Profil 1"])
        #expect(library.myList.isEmpty)
        auth.logout()
        _ = engine
    }

    @Test func signingInToTheSameAccountAfterARevokeKeepsTheProfiles() throws {
        let (engine, profiles, library, auth) = try household()
        auth.setAuthenticated(token: "old", email: "same@example.com")
        auth.handleRevokedSession()

        auth.setAuthenticated(token: "again", email: "Same@Example.com")

        #expect(profiles.profiles.map(\.name).contains("Léa"))
        #expect(!library.myList.isEmpty)
        auth.logout()
        _ = engine
    }

    @Test func guestProfilesMadeAfterContinuingWithoutAccountSurviveASignIn() throws {
        let (engine, profiles, _, auth) = try household()
        auth.setAuthenticated(token: "old", email: "old@example.com")
        auth.handleRevokedSession()
        engine.continueWithoutAccount()
        try profiles.update(profiles.activeID, name: "Tom", avatar: profiles.active.avatar)

        auth.setAuthenticated(token: "new", email: "new@example.com")

        #expect(profiles.profiles.map(\.name).contains("Tom"))
        auth.logout()
    }

    @Test func addingAnExtensionPostsItsURLWithTheAccountToken() throws {
        let auth = AuthService(credentials: InMemoryCredentialStorage())
        auth.setAuthenticated(token: "jwt", email: "a@example.com")
        defer { auth.logout() }

        let request = try auth.addonRequest(manifestURL: "https://addon.example/manifest.json", method: "POST")

        #expect(request.httpMethod == "POST")
        #expect(request.url?.path == "/api/account/addons")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer jwt")
        let body = try #require(request.httpBody.flatMap { try JSONSerialization.jsonObject(with: $0) as? [String: String] })
        #expect(body == ["manifestUrl": "https://addon.example/manifest.json"])
    }

    @Test func theSharedServiceKeepsTestCredentialsOutOfTheKeychain() {
        #expect(AuthService.shared.credentials is InMemoryCredentialStorage)
    }

    @Test func changingAnExtensionWhileSignedOutIsRefused() {
        let auth = AuthService(credentials: InMemoryCredentialStorage())
        auth.logout()
        #expect(throws: URLError.self) { try auth.addonRequest(manifestURL: "https://addon.example/manifest.json", method: "DELETE") }
    }

    private func household() throws -> (CloudSyncEngine, ProfileStore, LibraryStore, AuthService) {
        let defaults = makeDefaults()
        let profiles = ProfileStore(defaults: defaults)
        profiles.plan = .ultra
        _ = try profiles.create(name: "Léa")
        let library = LibraryStore(profileID: profiles.activeID, defaults: defaults)
        library.toggleMyList(movie("tt1"))
        let extensions = ExtensionStore(storage: InMemorySecretStorage([]), profileStorage: InMemorySecretStorage())
        let auth = AuthService(credentials: InMemoryCredentialStorage())
        let engine = CloudSyncEngine(auth: auth, profiles: profiles, library: library, extensions: extensions,
                                     defaults: defaults)
        return (engine, profiles, library, auth)
    }
}
