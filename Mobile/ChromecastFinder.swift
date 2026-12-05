import MobileVLCKit
import Network
import Observation

/// The Chromecasts on the Wi-Fi, found by libVLC's renderer discovery (ADR 0060). The iOS build of MobileVLCKit
/// ships `bonjour_renderer` (Apple's mDNS), not `microdns_renderer`.
@MainActor
@Observable
final class ChromecastFinder: NSObject, VLCRendererDiscovererDelegate {
    static let shared = ChromecastFinder()

    private(set) var devices: [VLCRendererItem] = []
    @ObservationIgnored private var discoverer: VLCRendererDiscoverer?
    /// The same devices as their own announcements describe them: libVLC keeps their address to itself.
    @ObservationIgnored private(set) var services: [CastService] = []
    @ObservationIgnored private var browser: NWBrowser?

    /// Starts once and keeps listening: a renderer item must stay alive while it plays.
    func start() {
        browseServices()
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

    /// Where to reach that device and what model it is; nil when no announcement, or more than one, has its name
    /// (two TVs of the same model): the film must not go to the wrong one.
    func service(for device: VLCRendererItem) -> CastService? {
        let matches = services.filter { CastDeviceLabels.names(device.name, friendlyName: $0.name, model: $0.model) }
        return matches.count == 1 ? matches[0] : nil
    }

    private func browseServices() {
        guard browser == nil else { return }
        let browser = NWBrowser(for: .bonjourWithTXTRecord(type: "_googlecast._tcp", domain: nil), using: .tcp)
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            let found = results.compactMap(CastService.init)
            Task { @MainActor in self?.services = found }
        }
        browser.start(queue: .main)
        self.browser = browser
    }

    /// libVLC reports a device once per network interface. Its iOS discovery fills no icon address, so two TVs left
    /// on the same factory name still show as one.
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

/// A Chromecast as it announces itself on the Wi-Fi (`_googlecast._tcp`).
struct CastService: Sendable {
    /// The name its owner gave it (`fn`).
    let name: String
    /// `Chromecast`, `Chromecast Ultra`, a TV's model (`md`): says what film formats it can show.
    let model: String?
    let endpoint: NWEndpoint

    init(name: String, model: String?, endpoint: NWEndpoint) {
        (self.name, self.model, self.endpoint) = (name, model, endpoint)
    }

    init?(_ result: NWBrowser.Result) {
        guard case .bonjour(let record) = result.metadata, let name = record["fn"] else { return nil }
        self.init(name: name, model: record["md"], endpoint: result.endpoint)
    }
}
