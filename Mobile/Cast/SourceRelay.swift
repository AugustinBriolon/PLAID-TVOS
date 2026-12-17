import Foundation
import Network

/// The film's own server, as the conversion's libVLC sees it: a server on the phone that fetches each request from
/// the source and hands the bytes on, showing them to a subtitle tap on the way (ADR 0060). The film is downloaded
/// once, as before; nothing is kept but the subtitle lines.
final class SourceRelay: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    /// Where libVLC reads the film.
    private(set) var url: URL?
    private let source: URL
    private let tap: FilmSubtitleTap
    private let listener: NWListener
    private let queue = DispatchQueue(label: "plaid.source-relay")
    private lazy var session = URLSession(configuration: .default, delegate: self, delegateQueue: {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        queue.underlyingQueue = self.queue
        return queue
    }())
    private var transfers: [Int: Transfer] = [:]

    /// One request of libVLC's, from a point of the file: its connection, its download and what reads it.
    private final class Transfer {
        let connection: NWConnection
        let reader: FilmSubtitleTap.Reader
        var inFlight = 0
        var suspended = false
        init(connection: NWConnection, reader: FilmSubtitleTap.Reader) { (self.connection, self.reader) = (connection, reader) }
    }

    /// Bytes handed to libVLC and not yet taken: past this the download waits, as libVLC's own would.
    private static let mostInFlight = 4 << 20

    init(source: URL, tap: FilmSubtitleTap) throws {
        self.source = source
        self.tap = tap
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
        listener = try NWListener(using: parameters)
    }

    func start() async throws {
        listener.newConnectionHandler = { [weak self] connection in
            guard let self else { return connection.cancel() }
            connection.start(queue: self.queue)
            self.readHead(of: connection, buffered: Data())
        }
        let port: UInt16 = try await withCheckedThrowingContinuation { continuation in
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
        // The source's own path and name: libVLC picks its demuxer from them too.
        url = URL(string: "http://127.0.0.1:\(port)/\(source.lastPathComponent.isEmpty ? "film" : source.lastPathComponent)")
    }

    func stop() {
        listener.cancel()
        session.invalidateAndCancel()
        queue.async { [self] in
            transfers.values.forEach { $0.connection.cancel() }
            transfers = [:]
        }
    }

    private func readHead(of connection: NWConnection, buffered: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] data, _, _, error in
            guard let self, error == nil, let data, !data.isEmpty else { return connection.cancel() }
            let head = buffered + data
            guard let end = head.range(of: Data("\r\n\r\n".utf8)) else {
                return head.count < 32_768 ? self.readHead(of: connection, buffered: head) : connection.cancel()
            }
            guard let request = HTTPRequestHead(Data(head[..<end.lowerBound])) else { return connection.cancel() }
            self.forward(request, on: connection)
        }
    }

    /// libVLC asks a part of the film: the same part is asked of the source.
    private func forward(_ request: HTTPRequestHead, on connection: NWConnection) {
        var asked = URLRequest(url: source)
        asked.httpMethod = request.method == "HEAD" ? "HEAD" : "GET"
        if let range = request.range { asked.setValue(range, forHTTPHeaderField: "Range") }
        let task = session.dataTask(with: asked)
        let start = request.range.flatMap { Int($0.dropFirst("bytes=".count).prefix { $0 != "-" }) } ?? 0
        let transfer = Transfer(connection: connection, reader: tap.reader(from: start))
        transfers[task.taskIdentifier] = transfer
        // libVLC hangs up to jump elsewhere: that download stops.
        connection.stateUpdateHandler = { [weak self, weak task] state in
            if case .cancelled = state { task?.cancel() }
            if case .failed = state { task?.cancel(); self?.queue.async { connection.cancel() } }
        }
        task.resume()
        #if DEBUG
        CastDiagnostics.shared.note("relay: \(request.method) \(request.range ?? "whole file")")
        #endif
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard let transfer = transfers[dataTask.taskIdentifier], let response = response as? HTTPURLResponse else { return completionHandler(.cancel) }
        var lines = ["HTTP/1.1 \(response.statusCode) \(HTTPURLResponse.localizedString(forStatusCode: response.statusCode))", "Connection: close"]
        for name in ["Content-Length", "Content-Range", "Content-Type", "Accept-Ranges", "Last-Modified", "ETag"] {
            if let value = response.value(forHTTPHeaderField: name) { lines.append("\(name): \(value)") }
        }
        // A server that ignored the range sends the film from its start: the reader starts there too.
        if response.statusCode == 200 { transfers[dataTask.taskIdentifier] = Transfer(connection: transfer.connection, reader: tap.reader(from: 0)) }
        transfer.connection.send(content: Data((lines.joined(separator: "\r\n") + "\r\n\r\n").utf8), completion: .contentProcessed { _ in })
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard let transfer = transfers[dataTask.taskIdentifier] else { return }
        transfer.reader.append(data)
        transfer.inFlight += data.count
        if transfer.inFlight > Self.mostInFlight, !transfer.suspended {
            transfer.suspended = true
            dataTask.suspend()
        }
        transfer.connection.send(content: data, completion: .contentProcessed { [weak self, weak dataTask] error in
            self?.queue.async {
                guard error == nil else { dataTask?.cancel(); return }
                transfer.inFlight -= data.count
                if transfer.suspended, transfer.inFlight < Self.mostInFlight / 2 {
                    transfer.suspended = false
                    dataTask?.resume()
                }
            }
        })
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let transfer = transfers.removeValue(forKey: task.taskIdentifier) else { return }
        // After the last bytes: libVLC reads to the end of what was sent, then sees the connection close.
        transfer.connection.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in
            transfer.connection.cancel()
        })
    }
}
