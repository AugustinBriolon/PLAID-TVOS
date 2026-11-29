import Foundation

/// One film being sent to a TV as AirPlay video: its conversion, its files and the server the TV reads them from.
@MainActor
final class AirPlayVideoSession {
    /// The playlist an `AVPlayer` opens; on the phone's Wi-Fi address, since the TV downloads it too.
    let playlist: URL
    private let store: AirPlayVideoStore
    private let server: LocalMediaServer
    private let converter: AirPlayVideoConverter

    struct ConversionTimedOut: Error {}

    /// A film libVLC cannot rewrap (VC-1) or a dead link never gives a first segment.
    private static let firstSegmentTimeout: Duration = .seconds(20)

    /// Starts converting `source` from `seconds` and returns once the first segment can be played.
    static func start(source: URL, at seconds: Double, audioTrack: Int32? = nil) async throws -> AirPlayVideoSession {
        let store = try AirPlayVideoStore()
        let root = "/\(UUID().uuidString)/"
        let server = try LocalMediaServer(root: root) { [store] name in store.answer(for: name) }
        let port = try await server.start()
        let converter = AirPlayVideoConverter(store: store)
        let (ready, isReady) = AsyncStream.makeStream(of: Void.self)
        try converter.start(source: source, at: seconds, audioTrack: audioTrack) { isReady.yield() }
        let address = "http://\(Self.wifiAddress() ?? "127.0.0.1"):\(port)\(root)\(AirPlayVideoStore.playlistName)"
        let session = AirPlayVideoSession(playlist: URL(string: address)!, store: store, server: server, converter: converter)
        do {
            try await withThrowingTaskGroup(of: Void.self) { group in
                group.addTask { for await _ in ready { return } }
                group.addTask {
                    try await Task.sleep(for: firstSegmentTimeout)
                    throw ConversionTimedOut()
                }
                try await group.next()
                group.cancelAll()
            }
        } catch {
            session.stop()
            throw error
        }
        return session
    }

    private init(playlist: URL, store: AirPlayVideoStore, server: LocalMediaServer, converter: AirPlayVideoConverter) {
        self.playlist = playlist
        self.store = store
        self.server = server
        self.converter = converter
    }

    func stop() {
        converter.stop()
        server.stop()
        // The reading thread ends once libVLC has closed the pipe; the files can go a little later.
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 5) { [store] in store.remove() }
    }

    /// The phone's IPv4 address on the Wi-Fi (`en0`), which the TV reaches it at.
    private static func wifiAddress() -> String? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return nil }
        defer { freeifaddrs(list) }
        for interface in sequence(first: list, next: { $0?.pointee.ifa_next }) {
            guard let interface = interface?.pointee, let address = interface.ifa_addr,
                  address.pointee.sa_family == UInt8(AF_INET), String(cString: interface.ifa_name) == "en0" else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(address, socklen_t(address.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 else { continue }
            return String(cString: host)
        }
        return nil
    }
}
