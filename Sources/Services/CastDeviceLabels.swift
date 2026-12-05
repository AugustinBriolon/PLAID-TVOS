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
}
