import Foundation
import Testing

/// arm64 is mandatory (ITMS-90502 rejects a 64-bit binary without it); anything more would hide the app from some Apple TVs.
struct InfoPlistTests {
    @Test func appRequiresOnlyArm64() {
        #expect(Bundle.main.object(forInfoDictionaryKey: "UIRequiredDeviceCapabilities") as? [String] == ["arm64"])
    }
}
