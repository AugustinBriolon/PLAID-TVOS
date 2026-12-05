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
    }

    private static let key = "castDevices"
    private let defaults: UserDefaults
    private let lock = NSLock()

    public init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    /// Every device cast to, most recent first.
    public var devices: [Device] {
        lock.withLock { stored }
    }

    /// What the device plays: as learned, else as its model says.
    public func profile(id: String?, model: String?) -> CastDeviceProfile {
        lock.withLock { stored.first { $0.id == id }?.profile } ?? .forModel(model)
    }

    /// Records a cast's outcome; the device moves to the front.
    public func learn(id: String, name: String, model: String?, media: CastMedia, played: Bool) {
        lock.withLock {
            var devices = stored
            var device = devices.first { $0.id == id } ?? Device(id: id, name: name, model: model, profile: .forModel(model))
            device.name = name
            played ? device.profile.learn(played: media) : device.profile.learn(refused: media)
            devices.removeAll { $0.id == id }
            devices.insert(device, at: 0)
            defaults.set(try? JSONEncoder().encode(Array(devices.prefix(Self.limit))), forKey: Self.key)
        }
    }

    private static let limit = 12

    private var stored: [Device] {
        defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([Device].self, from: $0) } ?? []
    }
}
