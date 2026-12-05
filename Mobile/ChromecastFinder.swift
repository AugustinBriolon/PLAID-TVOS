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

    /// The device's name, numbered when another device has the same one.
    func label(for device: VLCRendererItem) -> String {
        let labels = CastDeviceLabels.labels(for: devices.map(\.name))
        return devices.firstIndex { $0 === device }.map { labels[$0] } ?? device.name
    }

    /// The name alone is not a device: two TVs of the same model announce the same one. The icon's address carries
    /// the device's own IP.
    private nonisolated static func key(_ item: VLCRendererItem) -> String { "\(item.name)|\(item.iconURI)" }

    nonisolated func rendererDiscovererItemAdded(_ rendererDiscoverer: VLCRendererDiscoverer, item: VLCRendererItem) {
        let key = Self.key(item)
        Task { @MainActor in
            if !self.devices.contains(where: { Self.key($0) == key }) { self.devices.append(item) }
        }
    }

    nonisolated func rendererDiscovererItemDeleted(_ rendererDiscoverer: VLCRendererDiscoverer, item: VLCRendererItem) {
        let key = Self.key(item)
        Task { @MainActor in self.devices.removeAll { Self.key($0) == key } }
    }
}
