import Foundation

/// What libVLC's Chromecast output said during the latest casts, for a tester to export from Settings (ADR 0060):
/// only Debug builds keep libVLC's full log, and a failed cast otherwise leaves no trace on the phone.
/// Lines are filtered (cast modules, plus every warning and error) and every URL is cut to its host, since a source
/// URL may embed the account's debrid key.
public final class CastDiagnostics: @unchecked Sendable {
    public static let shared = CastDiagnostics(
        file: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("plaid-cast-diagnostic.txt"), beats: true)

    /// libVLC levels: 0 error, 1 warning, 2 info, 3 debug.
    public static let warningLevel = 1
    /// Modules of the cast chain: the Chromecast output, its control and proxy, conversion and the local HTTP server.
    private static let castModules = ["chromecast", "cc_", "transcode", "http", "sout", "stream_out", "mux", "avformat"]

    /// What the server keeps of one cast: 300 lines of 240 characters (backend `reports.ts`).
    public static let sessionCapacity = 300
    public static let sessionLineLength = 240
    /// A cast's first lines say what was cast, to what and from where: they stay whatever comes after.
    public static let sessionHead = 40
    /// How many times a session keeps the same line (libVLC repeats some on every request); the rest is counted.
    public static let repeatsKept = 2
    private static let repeatsListed = 8
    /// libVLC's requests to the film's own server, of which a film makes hundreds: the first ones show the link works.
    public static let sourceRequestsKept = 12
    /// A process iOS froze writes nothing, so a report cannot tell it from a quiet cast: beats a second apart that
    /// come this late say it was frozen.
    public static let freezeGap: TimeInterval = 5

    public let file: URL
    private let capacity: Int
    private let lock = NSLock()
    private var lines: [String] = []
    /// The current cast's lines, sent to the server when it ends (`endSession`); nil while nothing is cast.
    private var session: Session?
    private let beats: Bool
    private var beatTimer: DispatchSourceTimer?
    private var lastBeat: Date?

    private struct Session {
        var head: [String] = []
        var tail: [String] = []
        var dropped = 0
        var seen: [String: Int] = [:]
        var sourceRequests = 0
    }

    /// `beats`: a clock of its own during each cast (`beat`); tests give the beats themselves.
    public init(file: URL, capacity: Int = 1500, beats: Bool = false) {
        self.file = file
        self.capacity = capacity
        self.beats = beats
    }

    public static func keeps(module: String, level: Int) -> Bool {
        level <= warningLevel || castModules.contains { module.localizedCaseInsensitiveContains($0) }
    }

    /// Warnings libVLC prints at every start whatever the film: options and a sound meter its iOS build lacks. A dozen
    /// of them filled the first lines of each report.
    public static func isKnownNoise(_ message: String) -> Bool {
        (message.hasPrefix("option ") && message.hasSuffix(" does not exist")) || message.hasPrefix("cannot add user audio meter")
    }

    /// Cuts every URL to `scheme://host:port` (the cast server's and the TV's addresses stay, paths and queries go)
    /// and every request line to its method: libVLC logs `GET /<addon key>/…` for the film's own server.
    public static func redact(_ text: String) -> String {
        text.replacing(/[a-zA-Z][a-zA-Z0-9+.\-]*:\/\/[^\s"'<>]+/) { match in
            let raw = String(match.output)
            guard let parts = URLComponents(string: raw), let scheme = parts.scheme, let host = parts.host else {
                return "<url>"
            }
            let port = parts.port.map { ":\($0)" } ?? ""
            let rest = raw.dropFirst("\(scheme)://".count).contains("/") ? "/…" : ""
            return "\(scheme)://\(host)\(port)\(rest)"
        }
        .replacing(/\b(GET|HEAD|POST|PUT|OPTIONS) \/\S*/) { "\($0.output.1) /…" }
    }

    /// libVLC's request or response in one short line: the request line or status, and the few headers that tell
    /// what was asked and answered. The rest (agents, dates, cache rules) filled reports and was cut mid-header.
    public static func compactHTTP(_ message: String) -> String {
        let parts = message.components(separatedBy: "  ").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard parts.count > 1 else { return message }
        let kept = ["host:", "range:", "content-type:", "content-length:", "content-range:", "location:"]
        return ([parts[0]] + parts.dropFirst().filter { part in kept.contains { part.lowercased().hasPrefix($0) } }).joined(separator: "  ")
    }

    /// A line from libVLC, kept only during a cast and when it says something about it. The logger stays attached
    /// to libVLC after a cast: detaching it while the player stops froze the app (ADR 0060).
    public func record(module: String, level: Int, message: String) {
        guard Self.keeps(module: module, level: level), !Self.isKnownNoise(message) else { return }
        let isSourceRequest = level > Self.warningLevel && module.localizedCaseInsensitiveContains("http")
        let allowed: Bool = lock.withLock {
            guard session != nil else { return false }
            guard isSourceRequest else { return true }
            session?.sourceRequests += 1
            if (session?.sourceRequests ?? 0) > Self.sourceRequestsKept { session?.dropped += 1; return false }
            return true
        }
        guard allowed else { return }
        append("[\(module)] \(isSourceRequest ? Self.compactHTTP(message) : message)")
    }

    /// A line from Plaid itself: the device picked, the source, the player's phase.
    public func note(_ message: String) {
        append("### \(message)")
    }

    /// Starts collecting a new cast's lines; the export file keeps every cast.
    public func beginSession() {
        lock.withLock {
            session = Session()
            lastBeat = Date()
            guard beats, beatTimer == nil else { return }
            // Off the main thread: a busy player is not a frozen process.
            let timer = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
            timer.schedule(deadline: .now() + 1, repeating: 1)
            timer.setEventHandler { [weak self] in self?.beat() }
            timer.resume()
            beatTimer = timer
        }
    }

    /// One beat of the cast's clock: a beat that comes `freezeGap` after the last one is noted.
    public func beat(at now: Date = Date()) {
        let gap: TimeInterval? = lock.withLock {
            guard session != nil else { return nil }
            defer { lastBeat = now }
            return lastBeat.map(now.timeIntervalSince).flatMap { $0 > Self.freezeGap ? $0 : nil }
        }
        if let gap { note("process frozen \(Int(gap)) s") }
    }

    /// The finished cast's lines, emptied so that a cast is sent once: its first lines, how many were left out, its
    /// last lines, then the lines that kept coming back.
    public func endSession() -> [String] {
        lock.withLock {
            defer { session = nil }
            beatTimer?.cancel()
            beatTimer = nil
            guard let session else { return [] }
            let repeated = session.seen.filter { $0.value > Self.repeatsKept }.sorted { $0.value > $1.value }
                .prefix(Self.repeatsListed).map { "### repeated \($0.value) times: \($0.key)" }
            var room = Self.sessionCapacity - session.head.count - repeated.count
            // The marker takes a line of its own as soon as anything is left out.
            if session.dropped > 0 || session.tail.count > room { room -= 1 }
            let dropped = session.dropped + max(session.tail.count - room, 0)
            let marker = dropped > 0 ? ["### … \(dropped) lines left out"] : []
            return (session.head + marker + session.tail.suffix(room) + repeated).map { String($0.prefix(Self.sessionLineLength)) }
        }
    }

    public var text: String {
        lock.withLock { lines.joined(separator: "\n") }
    }

    /// Writes the lines kept so far, after `header`, and returns the file to share.
    public func write(header: String) throws -> URL {
        try (header + "\n\n" + text + "\n").write(to: file, atomically: true, encoding: .utf8)
        return file
    }

    private func append(_ line: String) {
        let stamp = Date().formatted(.iso8601.time(includingFractionalSeconds: true))
        let text = Self.redact(line)
        let entry = "\(stamp) \(text)"
        lock.withLock {
            lines.append(entry)
            if lines.count > capacity { lines.removeFirst(lines.count - capacity) }
            guard session != nil else { return }
            session?.seen[text, default: 0] += 1
            if (session?.seen[text] ?? 0) > Self.repeatsKept { return }
            if (session?.head.count ?? 0) < Self.sessionHead { session?.head.append(entry); return }
            session?.tail.append(entry)
            if (session?.tail.count ?? 0) > Self.sessionCapacity {
                session?.tail.removeFirst()
                session?.dropped += 1
            }
        }
    }

    /// A codec as libVLC numbers it (four characters packed in an integer, first one lowest): `h264`, `hevc`, `eac3`.
    public static func fourCC(_ code: UInt32) -> String {
        let characters = (0..<4).map { UInt8(truncatingIfNeeded: code >> (8 * UInt32($0))) }
        let text = String(decoding: characters, as: UTF8.self).trimmingCharacters(in: .whitespaces)
        return text.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-") } && !text.isEmpty ? text : String(code, radix: 16)
    }
}
