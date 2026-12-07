import Foundation
import Network

/// The phone's own HTTP server for AirPlay video: the TV downloads the converted film from it over the Wi-Fi.
/// HTTP/1.1 with byte ranges, which Apple's players require; files live under a random path only the session knows.
final class LocalMediaServer: @unchecked Sendable {
    private let listener: NWListener
    private let queue = DispatchQueue(label: "plaid.airplay-video.server")
    private let root: String
    private let answer: @Sendable (String) -> AirPlayVideoStore.Answer?
    /// For the cast diagnostic; only touched on `queue`.
    private var requests = 0
    private var agents: Set<String> = []
    /// Told each new user agent: a Chromecast's says which generation it is. Set before `start`.
    var onUserAgent: (@Sendable (String) -> Void)?

    /// A request the TV waited this long for is worth a line however many came before.
    private static let slowAnswer: TimeInterval = 2
    private static let firstRequestsNoted = 8

    /// - Parameter root: the secret first path component, e.g. `/3f2a…/`.
    init(root: String, answer: @escaping @Sendable (String) -> AirPlayVideoStore.Answer?) throws {
        listener = try NWListener(using: .tcp)
        self.root = root
        self.answer = answer
    }

    /// Starts listening and returns the port the system picked.
    func start() async throws -> UInt16 {
        listener.newConnectionHandler = { [weak self] connection in
            guard let self else { return }
            connection.start(queue: self.queue)
            Self.debugLog("connection from \(connection.endpoint)")
            self.read(from: connection, buffered: Data())
        }
        return try await withCheckedThrowingContinuation { continuation in
            listener.stateUpdateHandler = { [listener] state in
                switch state {
                case .ready:
                    listener.stateUpdateHandler = nil
                    continuation.resume(returning: listener.port?.rawValue ?? 0)
                case .failed(let error):
                    listener.stateUpdateHandler = nil
                    continuation.resume(throwing: error)
                default: break
                }
            }
            listener.start(queue: queue)
        }
    }

    func stop() {
        listener.cancel()
    }

    private static let endOfHead = Data("\r\n\r\n".utf8)

    /// Serves the requests on a connection one after another: players keep it open.
    private func read(from connection: NWConnection, buffered: Data) {
        if let end = buffered.range(of: Self.endOfHead) {
            let rest = Data(buffered[end.upperBound...])
            respond(to: Data(buffered[..<end.lowerBound]), on: connection) { [weak self] sent in
                if sent { self?.read(from: connection, buffered: rest) } else { connection.cancel() }
            }
            return
        }
        guard buffered.count < 32_768 else { return connection.cancel() }
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] data, _, isComplete, error in
            guard let self, error == nil, let data, !data.isEmpty, !isComplete || !data.isEmpty else { return connection.cancel() }
            self.read(from: connection, buffered: buffered + data)
        }
    }

    private func respond(to head: Data, on connection: NWConnection, done: @escaping @Sendable (Bool) -> Void) {
        guard let request = HTTPRequestHead(head), request.path.hasPrefix(root) else {
            return send(HTTPResponseHead.notFound, on: connection, done: done)
        }
        Self.debugLog("\(connection.endpoint) asks \(request.path.dropFirst(root.count)) \(request.range ?? "")")
        guard request.method != "OPTIONS" else { return send(HTTPResponseHead.preflight, on: connection, done: done) }
        requests += 1
        let isEarly = requests <= Self.firstRequestsNoted
        if let agent = request.userAgent, agents.insert(agent).inserted {
            CastDiagnostics.shared.note("stream asked by \(connection.endpoint): \(agent)")
            onUserAgent?(agent)
        }
        // Off the server's queue: an answer may wait many seconds for a segment being converted.
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            let name = String(request.path.dropFirst(root.count))
            let asked = Date()
            let found = answer(name)
            let waited = Date().timeIntervalSince(asked)
            // The first requests show the TV reads the stream; after them, only what went wrong or made it wait.
            if isEarly || found == nil || waited >= Self.slowAnswer {
                CastDiagnostics.shared.note("stream: \(request.method) \(name) \(request.range ?? "") → \(found == nil ? "404" : "found") after \(String(format: "%.1f", waited)) s")
            }
            respond(to: request, with: found, on: connection, done: done)
        }
    }

    private func respond(to request: HTTPRequestHead, with answer: AirPlayVideoStore.Answer?, on connection: NWConnection,
                         done: @escaping @Sendable (Bool) -> Void) {
        guard let answer else { return send(HTTPResponseHead.notFound, on: connection, done: done) }
        switch answer {
        case .text(let body, let contentType):
            let head = HTTPResponseHead.found(contentType: contentType, size: body.count, range: nil)
            send(request.method == "HEAD" ? head : head + body, on: connection, done: done)
        case .file(let url, let contentType):
            sendFile(url, contentType: contentType, request: request, on: connection, done: done)
        }
    }

    private func sendFile(_ url: URL, contentType: String, request: HTTPRequestHead, on connection: NWConnection,
                          done: @escaping @Sendable (Bool) -> Void) {
        guard let size = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? Int,
              let file = try? FileHandle(forReadingFrom: url) else {
            return send(HTTPResponseHead.notFound, on: connection, done: done)
        }
        let range = HTTPResponseHead.byteRange(request.range, size: size)
        let head = HTTPResponseHead.found(contentType: contentType, size: size, range: range)
        guard request.method != "HEAD" else { return send(head, on: connection, done: done) }
        try? file.seek(toOffset: UInt64(range?.lowerBound ?? 0))
        send(head, on: connection) { [weak self] sent in
            guard sent, let self else { return done(false) }
            self.sendBody(of: file, remaining: range?.count ?? size, on: connection, done: done)
        }
    }

    /// A megabyte at a time: a 4K segment is tens of megabytes.
    private func sendBody(of file: FileHandle, remaining: Int, on connection: NWConnection, done: @escaping @Sendable (Bool) -> Void) {
        guard remaining > 0 else { return done(true) }
        guard let chunk = try? file.read(upToCount: min(remaining, 1 << 20)), !chunk.isEmpty else { return done(false) }
        send(chunk, on: connection) { [weak self] sent in
            guard sent, let self else { return done(false) }
            self.sendBody(of: file, remaining: remaining - chunk.count, on: connection, done: done)
        }
    }

    private func send(_ data: Data, on connection: NWConnection, done: @escaping @Sendable (Bool) -> Void) {
        connection.send(content: data, completion: .contentProcessed { done($0 == nil) })
    }

    /// Debug builds note who downloads what (the TV itself for AirPlay video, or this phone) in Documents/server.log.
    private static func debugLog(_ text: String) {
        #if DEBUG
        let line = "\(Date().formatted(.iso8601.time(includingFractionalSeconds: true))) \(text)\n"
        guard let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        let file = documents.appendingPathComponent("server.log")
        if !FileManager.default.fileExists(atPath: file.path) { FileManager.default.createFile(atPath: file.path, contents: nil) }
        let handle = try? FileHandle(forWritingTo: file)
        _ = try? handle?.seekToEnd()
        handle?.write(Data(line.utf8))
        try? handle?.close()
        #endif
    }
}
