import Foundation

/// One film being sent to a TV as AirPlay video: its conversion, its files and the server the TV reads them from.
@MainActor
final class AirPlayVideoSession {
    /// The playlist an `AVPlayer` opens; on the phone's Wi-Fi address, since the TV downloads it too.
    let playlist: URL
    /// The whole film is in the playlist, on the film's own clock; else it starts where the session did, from zero.
    var isWholeFilm: Bool { store.plan != nil }
    func setStart(_ seconds: Double?) { store.setStart(seconds) }

    private let source: URL
    private let audioTrack: Int32?
    private let audioChannels: Int
    private let store: AirPlayVideoStore
    private let server: LocalMediaServer
    private var converter: AirPlayVideoConverter?
    /// What the conversions read the film through when subtitles are read as it converts.
    private var relay: SourceRelay?
    private var tap: FilmSubtitleTap?
    private var firstSegmentConverter: AirPlayVideoConverter?
    private var onFirstSegment: (@Sendable () -> Void)?

    struct ConversionTimedOut: Error {}
    struct NoWiFiAddress: Error {}

    /// A film libVLC cannot rewrap (VC-1) or a dead link never gives a first segment.
    private static let firstSegmentTimeout: Duration = .seconds(20)

    /// Starts converting `source` around `seconds` and returns once there is something to play.
    /// - Parameter plan: the film cut ahead on its keyframes, when the file lists them.
    /// - Parameter audioChannels: 6 (5.1 AAC) or 2, for a device that decodes stereo AAC only.
    /// - Parameter onUserAgent: each new user agent asking the stream: the TV's player says what it is.
    /// - Parameter subtitles: one subtitle track announced with the film; only a planned film carries it, since its
    ///   lines are on the film's clock.
    /// - Parameter servesFirstSegment: also makes the film's first segment, for a player that reads it wherever it starts.
    /// - Parameter waitsForFirstSegment: false returns as soon as the conversion runs. Not used: handed to AirPlay
    ///   video that early, the TV played the sound out of step (owner, The Frame, 2026-12-19). The sound's shift is
    ///   read from the audio session's latency as the conversion starts (`AirPlayVideoConverter`), and the TV taking
    ///   the stream meanwhile changes that latency.
    static func start(source: URL, at seconds: Double, audioTrack: Int32? = nil, audioChannels: Int = 6, plan: HLSPlan? = nil,
                      subtitles: AirPlaySubtitles? = nil, servesFirstSegment: Bool = false, waitsForFirstSegment: Bool = true,
                      onUserAgent: (@Sendable (String) -> Void)? = nil) async throws -> AirPlayVideoSession {
        let store = try AirPlayVideoStore(plan: plan)
        let root = "/\(UUID().uuidString)/"
        let subtitles = plan == nil ? nil : subtitles
        let server = try LocalMediaServer(root: root) { [store] name in
            subtitles?.answer(for: name, videoPlaylist: AirPlayVideoStore.playlistName, codecs: store.codecs) ?? store.answer(for: name)
        }
        server.onUserAgent = onUserAgent
        let port = try await server.start()
        // The TV can never reach the phone's own loopback: without a Wi-Fi address, say so instead of sending it.
        var wifi = Self.wifiAddress()
        #if DEBUG
        // `PLAID_DEBUG_AIRPLAY_VIDEO_HOST=127.0.0.1`: a simulator's own player, which the Mac's firewall keeps off the
        // Wi-Fi address.
        if let host = ProcessInfo.processInfo.environment["PLAID_DEBUG_AIRPLAY_VIDEO_HOST"] { wifi = host }
        #endif
        guard let host = wifi else {
            server.stop()
            throw NoWiFiAddress()
        }
        let address = "http://\(host):\(port)\(root)\(subtitles == nil ? AirPlayVideoStore.playlistName : HLSSubtitles.masterName)"
        var converted = source
        var relay: SourceRelay?
        if let tap = subtitles?.tap {
            do {
                let started = try SourceRelay(source: source, tap: tap)
                try await started.start()
                if let url = started.url { (converted, relay) = (url, started) }
            } catch {
                CastDiagnostics.shared.note("subtitles: the relay did not start (\(error)): none read")
            }
        }
        let session = AirPlayVideoSession(playlist: URL(string: address)!, source: converted, audioTrack: audioTrack,
                                          audioChannels: audioChannels, store: store, server: server)
        (session.relay, session.tap) = (relay, relay == nil ? nil : subtitles?.tap)
        let (ready, isReady) = AsyncStream.makeStream(of: Void.self)
        session.onFirstSegment = { isReady.yield() }
        do {
            try session.convert(from: seconds)
            if servesFirstSegment, let plan, plan.index(at: seconds) > 0 { try session.convertFirstSegment() }
            // Only a whole-film stream: its playlist lists every segment from the start, so the player can ask now.
            if !waitsForFirstSegment, plan != nil { return session }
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

    private init(playlist: URL, source: URL, audioTrack: Int32?, audioChannels: Int, store: AirPlayVideoStore, server: LocalMediaServer) {
        self.playlist = playlist
        self.source = source
        self.audioTrack = audioTrack
        self.audioChannels = audioChannels
        self.store = store
        self.server = server
        store.onRestart = { [weak self] segment, run in
            Task { @MainActor in try? self?.restart(at: segment, run: run) }
        }
    }

    func stop() {
        store.cancel()
        converter?.stop()
        firstSegmentConverter?.stop()
        server.stop()
        if let tap { CastDiagnostics.shared.note("subtitles read as the film converted: \(tap.summary)") }
        // After libVLC's own stop, which waits for its reads to end.
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 2) { [relay] in relay?.stop() }
        // The reading threads end once libVLC has closed their pipes; the files can go a little later.
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 5) { [store] in store.remove() }
    }

    private func convert(from seconds: Double) throws {
        if let plan = store.plan { return store.prepare(plan.index(at: seconds)) }
        let converter = AirPlayVideoConverter(store: store, run: 0)
        self.converter = converter
        try converter.start(.init(source: source, audioTrack: audioTrack, startTime: seconds, audioChannels: audioChannels)) { [weak self] in
            Task { @MainActor in self?.onFirstSegment?() }
        }
    }

    private func convertFirstSegment() throws {
        store.expectFirstSegment()
        let converter = AirPlayVideoConverter(store: store, run: AirPlayVideoStore.firstSegmentRun)
        firstSegmentConverter = converter
        try converter.start(.init(source: source, audioTrack: audioTrack, firstSegment: 0, audioChannels: audioChannels)) { [weak converter] in
            Task { @MainActor in converter?.stop() }
        }
    }

    /// The store wants a conversion from `segment`: the TV asked for a part of the film that is not coming.
    private func restart(at segment: Int, run: Int) throws {
        converter?.stop()
        let converter = AirPlayVideoConverter(store: store, run: run)
        self.converter = converter
        try converter.start(.init(source: source, audioTrack: audioTrack, firstSegment: segment, audioChannels: audioChannels)) { [weak self] in
            Task { @MainActor in self?.onFirstSegment?() }
        }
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
