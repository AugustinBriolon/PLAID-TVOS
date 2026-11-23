import Foundation

/// Plaid household plan. Source of truth lives on the Worker account row; the app caches the last known value.
public enum PlaidPlan: String, Codable, Sendable, CaseIterable {
    case free
    case pro
    case ultra
}

/// What a plan includes (ADR 0036). The Worker enforces the device limits; the apps only describe them.
public struct PlanLimits: Equatable, Sendable {
    public let maxProfiles: Int
    /// Apple TV, iPhone and iPad together. `nil`: no limit.
    public let maxAppleDevices: Int?
    public let cloudSync: Bool
    public let canRenameDevices: Bool

    public static func forPlan(_ plan: PlaidPlan) -> PlanLimits {
        switch plan {
        case .free:
            PlanLimits(maxProfiles: 1, maxAppleDevices: 1, cloudSync: false, canRenameDevices: false)
        case .pro:
            PlanLimits(maxProfiles: 3, maxAppleDevices: 3, cloudSync: true, canRenameDevices: true)
        case .ultra:
            PlanLimits(maxProfiles: 6, maxAppleDevices: nil, cloudSync: true, canRenameDevices: true)
        }
    }

    public func canAddProfile(currentCount: Int) -> Bool { currentCount < maxProfiles }

    /// « 1 appareil Apple », « 3 appareils Apple » or « Appareils illimités », as the plans are sold.
    public var appleDevicesLabel: String {
        guard let maxAppleDevices else { return "Appareils illimités" }
        return maxAppleDevices == 1 ? "1 appareil Apple" : "\(maxAppleDevices) appareils Apple"
    }

    public var profilesLabel: String { maxProfiles == 1 ? "1 profil" : "\(maxProfiles) profils" }
}

public enum SessionKind: String, Codable, Sendable {
    case tv
    case browser
}
