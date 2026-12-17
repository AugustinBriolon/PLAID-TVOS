import Network
import Observation

/// The Apple TVs on this Wi-Fi, by model (« Apple TV 4K (3e génération) »), one entry each. Their AirPlay announcement
/// says it; « Lire sur » shows the account's screens that are here, not those left in another home (ADR 0060).
@MainActor
@Observable
final class AppleTVFinder {
    static let shared = AppleTVFinder()

    private(set) var models: [String] = []
    @ObservationIgnored private var browser: NWBrowser?

    /// Starts once and keeps listening, as `ChromecastFinder` does.
    func start() {
        guard browser == nil else { return }
        let browser = NWBrowser(for: .bonjourWithTXTRecord(type: "_airplay._tcp", domain: nil), using: .tcp)
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            let found = results.compactMap { result -> String? in
                guard case .bonjour(let record) = result.metadata, let model = record["model"], model.hasPrefix("AppleTV") else { return nil }
                return DeviceIdentity.modelName(forIdentifier: model)
            }
            Task { @MainActor in self?.models = found }
        }
        browser.start(queue: .main)
        self.browser = browser
    }
}
