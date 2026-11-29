import Foundation

/// What libVLC's Chromecast output said during the latest casts, for a tester to export from Settings (ADR 0060):
/// only Debug builds keep libVLC's full log, and a failed cast otherwise leaves no trace on the phone.
/// Lines are filtered (cast modules, plus every warning and error) and every URL is cut to its host, since a source
/// URL may embed the account's debrid key.
public final class CastDiagnostics: @unchecked Sendable {
    public static let shared = CastDiagnostics(
        file: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("plaid-cast-diagnostic.txt"))

    /// libVLC levels: 0 error, 1 warning, 2 info, 3 debug.
    public static let warningLevel = 1
    /// Modules of the cast chain: the Chromecast output, its control and proxy, conversion and the local HTTP server.
    private static let castModules = ["chromecast", "cc_", "transcode", "http", "sout", "stream_out", "mux", "avformat"]

    /// What the server keeps of one cast: its last 300 lines of 240 characters (backend `reports.ts`).
    public static let sessionCapacity = 300
    public static let sessionLineLength = 240

    public let file: URL
    private let capacity: Int
    private let lock = NSLock()
    private var lines: [String] = []
    /// The current cast's lines, sent to the server when it ends (`endSession`); nil while nothing is cast.
    private var session: [String]?

    public init(file: URL, capacity: Int = 1500) {
        self.file = file
        self.capacity = capacity
    }

    public static func keeps(module: String, level: Int) -> Bool {
        level <= warningLevel || castModules.contains { module.localizedCaseInsensitiveContains($0) }
    }

    /// Cuts every URL to `scheme://host:port`: the cast server's and the TV's addresses stay, paths and queries go.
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
    }

    /// A line from libVLC, kept only during a cast and when it says something about it. The logger stays attached
    /// to libVLC after a cast: detaching it while the player stops froze the app (ADR 0060).
    public func record(module: String, level: Int, message: String) {
        guard Self.keeps(module: module, level: level), lock.withLock({ session != nil }) else { return }
        append("[\(module)] \(message)")
    }

    /// A line from Plaid itself: the device picked, the source, the player's phase.
    public func note(_ message: String) {
        append("### \(message)")
    }

    /// Starts collecting a new cast's lines; the export file keeps every cast.
    public func beginSession() {
        lock.withLock { session = [] }
    }

    /// The finished cast's lines, emptied so that a cast is sent once.
    public func endSession() -> [String] {
        lock.withLock {
            defer { session = nil }
            return (session ?? []).map { String($0.prefix(Self.sessionLineLength)) }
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
        let entry = "\(stamp) \(Self.redact(line))"
        lock.withLock {
            lines.append(entry)
            if lines.count > capacity { lines.removeFirst(lines.count - capacity) }
            guard var current = session else { return }
            current.append(entry)
            if current.count > Self.sessionCapacity { current.removeFirst(current.count - Self.sessionCapacity) }
            session = current
        }
    }
}
