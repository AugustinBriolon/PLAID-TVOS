import Foundation

/// What the « Lire sur » sheet calls each cast device. Two TVs of the same model that nobody renamed announce the
/// same name (a Philips announces its model number), so repeated names are numbered in the order they were found.
public enum CastDeviceLabels {
    public static func labels(for names: [String]) -> [String] {
        var seen: [String: Int] = [:]
        return names.map { name in
            guard names.filter({ $0 == name }).count > 1 else { return name }
            seen[name, default: 0] += 1
            return "\(name) (\(seen[name]!))"
        }
    }

    /// Whether libVLC's name for a Chromecast is the device announcing `friendlyName` and `model` on the Wi-Fi:
    /// libVLC shows « Salon (Chromecast) », the announcement says `fn=Salon`, `md=Chromecast`.
    public static func names(_ rendererName: String, friendlyName: String, model: String?) -> Bool {
        rendererName == friendlyName || rendererName == "\(friendlyName) (\(model ?? ""))"
    }
}
