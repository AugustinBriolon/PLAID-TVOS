import Foundation
import Testing

/// App Review rejected 1.2 (guideline 2.3) because `arm64` in this key kept the app off its review device.
struct InfoPlistTests {
    @Test func appDeclaresNoRequiredDeviceCapabilities() {
        #expect(Bundle.main.object(forInfoDictionaryKey: "UIRequiredDeviceCapabilities") == nil)
    }
}
