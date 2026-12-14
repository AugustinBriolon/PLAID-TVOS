import Foundation

/// One message of the Cast protocol (CASTV2), as a Chromecast exchanges them over TLS on port 8009: a 4-byte length,
/// then a protobuf `CastMessage` whose payload is JSON (ADR 0060). Only what a sender needs: string payloads.
public struct CastMessage: Equatable, Sendable {
    public static let connection = "urn:x-cast:com.google.cast.tp.connection"
    public static let heartbeat = "urn:x-cast:com.google.cast.tp.heartbeat"
    public static let receiver = "urn:x-cast:com.google.cast.receiver"
    public static let media = "urn:x-cast:com.google.cast.media"
    /// The device itself, before any app is launched on it.
    public static let platform = "receiver-0"

    public var source: String
    public var destination: String
    public var namespace: String
    public var payload: String

    public init(source: String = "sender-0", destination: String, namespace: String, payload: String) {
        self.source = source
        self.destination = destination
        self.namespace = namespace
        self.payload = payload
    }

    /// The bytes to write on the socket.
    public var framed: Data {
        var body = Data([0x08, 0x00]) // protocol_version = CASTV2_1_0
        for (tag, text) in [(UInt8(0x12), source), (0x1A, destination), (0x22, namespace)] {
            body.append(tag)
            body.append(Self.varint(text.utf8.count))
            body.append(Data(text.utf8))
        }
        body.append(contentsOf: [0x28, 0x00]) // payload_type = STRING
        body.append(0x32)
        body.append(Self.varint(payload.utf8.count))
        body.append(Data(payload.utf8))
        return withUnsafeBytes(of: UInt32(body.count).bigEndian) { Data($0) } + body
    }

    /// Takes the next whole message off the front of what the socket has given so far; nil until one is complete.
    /// A frame that is not a readable message is dropped.
    public static func next(in buffer: inout Data) -> CastMessage? {
        while buffer.count >= 4 {
            let length = buffer.prefix(4).reduce(0) { $0 << 8 | Int($1) }
            guard length <= maximumLength else { buffer = Data(); return nil }
            guard buffer.count >= 4 + length else { return nil }
            let body = Data(buffer.dropFirst(4).prefix(length))
            buffer = Data(buffer.dropFirst(4 + length))
            if let message = CastMessage(protobuf: body) { return message }
        }
        return nil
    }

    /// The protocol's own limit on a message.
    private static let maximumLength = 65_536

    init?(protobuf: Data) {
        var fields: [Int: String] = [:]
        var bytes = protobuf[...]
        while let key = Self.readVarint(&bytes) {
            switch key & 7 {
            case 0:
                guard Self.readVarint(&bytes) != nil else { return nil }
            case 2:
                guard let length = Self.readVarint(&bytes), bytes.count >= length else { return nil }
                fields[key >> 3] = String(data: bytes.prefix(length), encoding: .utf8)
                bytes = bytes.dropFirst(length)
            default:
                return nil
            }
        }
        guard let source = fields[2], let destination = fields[3], let namespace = fields[4] else { return nil }
        self.init(source: source, destination: destination, namespace: namespace, payload: fields[6] ?? "")
    }

    private static func varint(_ value: Int) -> Data {
        var value = value
        var bytes = Data()
        repeat {
            bytes.append(UInt8(value & 0x7F) | (value > 0x7F ? 0x80 : 0))
            value >>= 7
        } while value > 0
        return bytes
    }

    private static func readVarint(_ bytes: inout Data.SubSequence) -> Int? {
        var value = 0
        for shift in stride(from: 0, to: 35, by: 7) {
            guard let byte = bytes.popFirst() else { return nil }
            value |= Int(byte & 0x7F) << shift
            if byte & 0x80 == 0 { return value }
        }
        return nil
    }
}

/// The JSON payloads a sender writes, and what it reads from the receiver's answers.
public enum CastPayload {
    /// Google's Default Media Receiver, the app libVLC launches too.
    public static let mediaReceiverApp = "CC1AD845"

    /// Loads a whole-film HLS playlist of fragmented MP4. `BUFFERED` with a playlist that lists the whole film is
    /// what gives the TV a timeline it can seek in: libVLC's own stream is announced `LIVE` (ADR 0060).
    public static func load(playlist: URL, title: String?, artwork: URL?, at seconds: Double, autoplay: Bool, requestID: Int) -> String {
        var metadata: [String: Any] = ["metadataType": 0]
        if let title { metadata["title"] = title }
        if let artwork { metadata["images"] = [["url": artwork.absoluteString]] }
        let media: [String: Any] = [
            "contentId": playlist.absoluteString, "contentType": "application/x-mpegurl", "streamType": "BUFFERED",
            "hlsSegmentFormat": "fmp4", "hlsVideoSegmentFormat": "fmp4", "metadata": metadata,
        ]
        return json(["type": "LOAD", "requestId": requestID, "autoplay": autoplay, "currentTime": seconds, "media": media])
    }

    public static func json(_ object: [String: Any]) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }

    /// What a `MEDIA_STATUS` says of the film on the TV.
    public struct MediaStatus: Equatable, Sendable {
        public var mediaSessionID: Int
        /// `PLAYING`, `PAUSED`, `BUFFERING` or `IDLE`.
        public var playerState: String
        /// Why it is `IDLE`: `FINISHED`, `ERROR`, `CANCELLED` or `INTERRUPTED`.
        public var idleReason: String?
        public var currentTime: Double
        public var duration: Double?
        public var streamType: String?
        public var supportedMediaCommands: Int
        /// The subtitle tracks the TV found in the stream and the ones it shows: the receiver lists an HLS stream's
        /// tracks itself, under its own ids, and drops any a sender names (ADR 0060). Empty when the status leaves
        /// the media out, as later ones do.
        public var textTrackIDs: [Int] = []
        public var activeTrackIDs: [Int] = []

        /// The subtitle track to turn on: the TV's first one, unless one is already shown.
        public var subtitleTrackToTurnOn: Int? {
            textTrackIDs.contains(where: activeTrackIDs.contains) ? nil : textTrackIDs.first
        }

        /// The TV lets its own remote and Google Home move in the film (bit 1 of the commands).
        public var canSeek: Bool { supportedMediaCommands & 2 != 0 }
    }

    /// The first status of a `MEDIA_STATUS` payload; nil when it lists none (nothing is loaded).
    public static func mediaStatus(_ payload: [String: Any]) -> MediaStatus? {
        guard let status = (payload["status"] as? [[String: Any]])?.first,
              let session = status["mediaSessionId"] as? Int, let state = status["playerState"] as? String else { return nil }
        let media = status["media"] as? [String: Any]
        let tracks = media?["tracks"] as? [[String: Any]] ?? []
        return MediaStatus(mediaSessionID: session, playerState: state, idleReason: status["idleReason"] as? String,
                           currentTime: (status["currentTime"] as? NSNumber)?.doubleValue ?? 0,
                           duration: (media?["duration"] as? NSNumber)?.doubleValue, streamType: media?["streamType"] as? String,
                           supportedMediaCommands: status["supportedMediaCommands"] as? Int ?? 0,
                           textTrackIDs: tracks.filter { $0["type"] as? String == "TEXT" }.compactMap { $0["trackId"] as? Int },
                           activeTrackIDs: status["activeTrackIds"] as? [Int] ?? [])
    }

    /// Shows these tracks of the loaded film; none turns subtitles off.
    public static func editTracks(active: [Int]) -> [String: Any] {
        ["type": "EDIT_TRACKS_INFO", "activeTrackIds": active]
    }

    /// The media receiver once it runs on the TV, from a `RECEIVER_STATUS`: where to address it (`transportId`) and
    /// the session to name when stopping it. Nil while it does not run.
    public static func mediaReceiver(_ payload: [String: Any]) -> (transport: String, session: String?)? {
        let applications = (payload["status"] as? [String: Any])?["applications"] as? [[String: Any]]
        guard let app = applications?.first(where: { $0["appId"] as? String == mediaReceiverApp }),
              let transport = app["transportId"] as? String else { return nil }
        return (transport, app["sessionId"] as? String)
    }
}
