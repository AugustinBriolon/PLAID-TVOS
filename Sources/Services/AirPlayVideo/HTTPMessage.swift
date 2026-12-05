import Foundation

/// The first lines of a request to the phone's own media server: all it needs to serve a file or a part of one.
public struct HTTPRequestHead: Equatable, Sendable {
    public let method: String
    /// Without the query.
    public let path: String
    /// The `Range` header as sent, e.g. `bytes=0-99`.
    public let range: String?
    /// Who asks: a TV's player names itself and its version.
    public let userAgent: String?

    /// - Parameter head: the bytes before the blank line that ends the headers.
    public init?(_ head: Data) {
        guard let text = String(data: head, encoding: .utf8) else { return nil }
        let lines = text.components(separatedBy: "\r\n")
        let request = lines[0].split(separator: " ")
        guard request.count == 3, request[2].hasPrefix("HTTP/") else { return nil }
        method = String(request[0])
        path = String(request[1].prefix { $0 != "?" })
        func header(_ name: String) -> String? {
            lines.dropFirst().lazy
                .compactMap { line -> String? in
                    guard let colon = line.firstIndex(of: ":"), line[..<colon].lowercased() == name else { return nil }
                    return line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                }
                .first
        }
        range = header("range")
        userAgent = header("user-agent")
    }
}

public enum HTTPResponseHead {
    /// The bytes a `Range` header asks for in a body of `size` bytes; nil to send the whole body.
    /// Apple's players ask for ranges and retry forever when they get the whole file instead.
    public static func byteRange(_ header: String?, size: Int) -> Range<Int>? {
        guard let header, header.hasPrefix("bytes="), size > 0 else { return nil }
        let bounds = header.dropFirst("bytes=".count).split(separator: "-", omittingEmptySubsequences: false)
        guard bounds.count == 2 else { return nil }
        if bounds[0].isEmpty {
            guard let suffix = Int(bounds[1]), suffix > 0 else { return nil }
            return max(size - suffix, 0)..<size
        }
        guard let start = Int(bounds[0]), start < size else { return nil }
        guard let end = Int(bounds[1]) else { return bounds[1].isEmpty ? start..<size : nil }
        return end >= start ? start..<min(end + 1, size) : nil
    }

    /// The status line and headers for a body of `size` bytes, or for the part `range` of it.
    public static func found(contentType: String, size: Int, range: Range<Int>?) -> Data {
        var lines = [range == nil ? "HTTP/1.1 200 OK" : "HTTP/1.1 206 Partial Content",
                     "Content-Type: \(contentType)", "Content-Length: \(range?.count ?? size)",
                     "Accept-Ranges: bytes", "Cache-Control: no-cache", "Connection: keep-alive"] + crossOrigin
        if let range { lines.append("Content-Range: bytes \(range.lowerBound)-\(range.upperBound - 1)/\(size)") }
        return Data((lines.joined(separator: "\r\n") + "\r\n\r\n").utf8)
    }

    /// A Chromecast plays the stream in a web player, which reads another origin's files only when the server allows
    /// it (the Shaka player refused the playlist without these, error 1002). Apple's players ignore them.
    private static let crossOrigin = ["Access-Control-Allow-Origin: *",
                                      "Access-Control-Expose-Headers: Content-Length, Content-Range, Accept-Ranges"]

    /// The answer to the `OPTIONS` request a web player may send before a `Range` request.
    public static let preflight = Data((["HTTP/1.1 204 No Content", "Content-Length: 0", "Connection: keep-alive",
                                         "Access-Control-Allow-Methods: GET, HEAD, OPTIONS", "Access-Control-Allow-Headers: *",
                                         "Access-Control-Allow-Private-Network: true", "Access-Control-Max-Age: 600"]
                                        + crossOrigin).joined(separator: "\r\n").appending("\r\n\r\n").utf8)

    public static let notFound = Data("HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: keep-alive\r\nAccess-Control-Allow-Origin: *\r\n\r\n".utf8)
}
