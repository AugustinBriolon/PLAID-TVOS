import Foundation

/// The Chromecasts this phone cast to, and what each one turned out to play (ADR 0060): a model name several
/// devices share only tells after a first cast. Kept in the app's own defaults, by the device's announced id;
/// nothing about the account, so it stays on the phone.
public final class CastDeviceMemory: @unchecked Sendable {
    public static let shared = CastDeviceMemory(defaults: .standard)

    public struct Device: Codable, Equatable, Sendable {
        public var id: String
        public var name: String
        public var model: String?
        public var profile: CastDeviceProfile

        public init(id: String, name: String, model: String?, profile: CastDeviceProfile) {
            (self.id, self.name, self.model, self.profile) = (id, name, model, profile)
        }
    }

    /// What an AirPlay screen's id starts with; the others are Chromecasts.
    public static let airPlayPrefix = "airplay:"

    private static let key = "castDevices.stereo"
    /// Where devices were kept while Chromecasts got 5.1 sound, which made them refuse films they can show.
    private static let surroundKey = "castDevices"
    private let defaults: UserDefaults
    private let lock = NSLock()

    public init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    /// Every device cast to, most recent first.
    public var devices: [Device] {
        lock.withLock { stored }
    }

    /// What the device plays: as learned, else as its model says (`fallback` for a device with no model: AirPlay).
    public func profile(id: String?, model: String?, fallback: CastDeviceProfile? = nil) -> CastDeviceProfile {
        lock.withLock { stored.first { $0.id == id }?.profile } ?? fallback ?? .forModel(model)
    }

    /// Records a cast's outcome; the device moves to the front.
    public func learn(id: String, name: String, model: String?, media: CastMedia, played: Bool, fallback: CastDeviceProfile? = nil) {
        update(id: id, name: name, model: model, fallback: fallback) { profile in
            played ? profile.learn(played: media) : profile.learn(refused: media)
        }
    }

    /// Changes what is known of a device (its user agent); the device moves to the front.
    public func update(id: String, name: String, model: String?, fallback: CastDeviceProfile? = nil,
                       _ change: (inout CastDeviceProfile) -> Void) {
        lock.withLock {
            var devices = stored
            var device = devices.first { $0.id == id } ?? Device(id: id, name: name, model: model, profile: fallback ?? .forModel(model))
            device.name = name
            change(&device.profile)
            devices.removeAll { $0.id == id }
            devices.insert(device, at: 0)
            defaults.set(try? JSONEncoder().encode(Array(devices.prefix(Self.limit))), forKey: Self.key)
        }
    }

    private static let limit = 12

    private var stored: [Device] {
        read(Self.key) ?? (read(Self.surroundKey) ?? []).map { device in
            guard !device.id.hasPrefix(Self.airPlayPrefix) else { return device }
            return Device(id: device.id, name: device.name, model: device.model, profile: .forModel(device.model))
        }
    }

    private func read(_ key: String) -> [Device]? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([Device].self, from: $0) }
    }
}
