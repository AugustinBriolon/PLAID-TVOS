import Testing
@testable import Plaid

/// The plans as sold (ADR 0036): profiles bound the household, Apple devices grow with the plan.
struct PlanLimitsTests {
    @Test func freeMatrix() {
        let limits = PlanLimits.forPlan(.free)
        #expect(limits.maxProfiles == 1)
        #expect(limits.maxAppleDevices == 1)
        #expect(limits.cloudSync == false)
        #expect(limits.canRenameDevices == false)
        #expect(limits.canAddProfile(currentCount: 0))
        #expect(!limits.canAddProfile(currentCount: 1))
        #expect(limits.profilesLabel == "1 profil")
        #expect(limits.appleDevicesLabel == "1 appareil Apple")
    }

    @Test func proMatrix() {
        let limits = PlanLimits.forPlan(.pro)
        #expect(limits.maxProfiles == 3)
        #expect(limits.maxAppleDevices == 3)
        #expect(limits.cloudSync)
        #expect(limits.canRenameDevices)
        #expect(limits.canAddProfile(currentCount: 2))
        #expect(!limits.canAddProfile(currentCount: 3))
        #expect(limits.appleDevicesLabel == "3 appareils Apple")
    }

    @Test func ultraMatrix() {
        let limits = PlanLimits.forPlan(.ultra)
        #expect(limits.maxProfiles == 6)
        #expect(limits.maxAppleDevices == nil)
        #expect(limits.cloudSync)
        #expect(limits.canRenameDevices)
        #expect(limits.profilesLabel == "6 profils")
        #expect(limits.appleDevicesLabel == "Appareils illimités")
    }
}
