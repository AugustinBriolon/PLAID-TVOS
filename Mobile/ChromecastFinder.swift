import MobileVLCKit
import Observation

/// The Chromecasts on the Wi-Fi, found by libVLC's renderer discovery (ADR 0060). The iOS build of MobileVLCKit
/// ships `bonjour_renderer` (Apple's mDNS), not `microdns_renderer`.
@MainActor
@Observable
final class ChromecastFinder: NSObject, VLCRendererDiscovererDelegate {
    static let shared = ChromecastFinder()

    private(set) var devices: [VLCRendererItem] = []
    @ObservationIgnored private var discoverer: VLCRendererDiscoverer?

    /// Starts once and keeps listening: a renderer item must stay alive while it plays.
    func start() {
        guard discoverer == nil, let found = VLCRendererDiscoverer(name: "bonjour_renderer") else { return }
        found.delegate = self
        found.start()
        discoverer = found
    }

    nonisolated func rendererDiscovererItemAdded(_ rendererDiscoverer: VLCRendererDiscoverer, item: VLCRendererItem) {
        Task { @MainActor in
            if !self.devices.contains(where: { $0.name == item.name }) { self.devices.append(item) }
        }
    }

    nonisolated func rendererDiscovererItemDeleted(_ rendererDiscoverer: VLCRendererDiscoverer, item: VLCRendererItem) {
        Task { @MainActor in self.devices.removeAll { $0.name == item.name } }
    }
}
