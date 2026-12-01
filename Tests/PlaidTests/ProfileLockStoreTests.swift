import Foundation
import Testing
@testable import Plaid

@MainActor
struct ProfileLockStoreTests {
    private let parent = UUID()
    private let child = UUID()

    @Test func aCodeLocksOnlyItsProfileAndSurvivesARelaunch() {
        let storage = InMemorySecretStorage()
        let locks = ProfileLockStore(storage: storage)
        #expect(!locks.isLocked(parent))
        #expect(locks.setCode("1234", for: parent))
        #expect(locks.isLocked(parent) && !locks.isLocked(child))
        // Setting it opens it for the person who set it; a relaunch asks again.
        #expect(!locks.needsCode(parent))
        let relaunched = ProfileLockStore(storage: storage)
        #expect(relaunched.needsCode(parent))
        #expect(!relaunched.unlock(parent, code: "0000"))
        #expect(relaunched.unlock(parent, code: "1234"))
        #expect(!relaunched.needsCode(parent))
        #expect(storage.values?.joined().contains("1234") == false, "only a salted hash is stored")
    }

    @Test func onlyFourDigitsAreAccepted() {
        let locks = ProfileLockStore(storage: InMemorySecretStorage())
        for bad in ["123", "12345", "12a4", "١٢٣٤", ""] { #expect(!locks.setCode(bad, for: parent), "\(bad)") }
    }

    @Test func aLongAbsenceLocksAgain() {
        let locks = ProfileLockStore(storage: InMemorySecretStorage())
        locks.setCode("1234", for: parent)
        locks.appBecameActive(after: 60)
        #expect(!locks.needsCode(parent))
        locks.appBecameActive(after: ProfileLockStore.relockAfter)
        #expect(locks.needsCode(parent))
    }

    @Test func aKeychainFailureKeepsThePreviousState() {
        let storage = InMemorySecretStorage()
        let locks = ProfileLockStore(storage: storage)
        storage.failsOnSave = true
        #expect(!locks.setCode("1234", for: parent))
        #expect(!locks.isLocked(parent))
        storage.failsOnSave = false
        locks.setCode("1234", for: parent)
        #expect(locks.removeCode(for: parent) && !locks.isLocked(parent))
    }
}
