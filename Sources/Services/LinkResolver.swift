import Foundation

/// Follows a source link to the file it points to, once. An extension's link (Torrentio and the like) asks the
/// debrid service to unlock the file each time it is opened; the address it redirects to can be read again freely.
/// Scrub previews open the stream dozens of times per film, so they use the final address (ADR 0049).
public enum LinkResolver {
    /// The address `url` redirects to, `url` itself when it does not redirect, nil when it cannot be reached.
    /// Asks for one byte only, and never follows the redirect.
    public static func finalURL(of url: URL, headers: [String: String] = [:]) async -> URL? {
        guard url.scheme?.lowercased().hasPrefix("http") == true else { return url }
        var request = URLRequest(url: url, timeoutInterval: 15)
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        request.setValue("bytes=0-0", forHTTPHeaderField: "Range")
        let stopper = RedirectStopper()
        let session = URLSession(configuration: .ephemeral, delegate: stopper, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        guard let (_, response) = try? await session.data(for: request), let http = response as? HTTPURLResponse else { return nil }
        return target(of: http, from: url)
    }

    /// Where a response sends the client: its `Location` for a redirect, the asked address for a success.
    static func target(of response: HTTPURLResponse, from url: URL) -> URL? {
        switch response.statusCode {
        case 300..<400:
            guard let location = response.value(forHTTPHeaderField: "Location") else { return nil }
            return URL(string: location, relativeTo: url)?.absoluteURL
        case 200..<300:
            return url
        default:
            return nil
        }
    }
}

private final class RedirectStopper: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? {
        nil
    }
}
