import Foundation
import Testing
@testable import Plaid

struct LinkResolverTests {
    private let source = URL(string: "https://addon.example/resolve/realdebrid/KEY/hash/1/file.mkv")!

    private func response(_ status: Int, location: String? = nil) -> HTTPURLResponse {
        HTTPURLResponse(url: source, statusCode: status, httpVersion: "HTTP/1.1",
                        headerFields: location.map { ["Location": $0] })!
    }

    @Test func aRedirectGivesItsTarget() {
        #expect(LinkResolver.target(of: response(302, location: "https://cdn.debrid.example/dl/abc/file.mkv"), from: source)?.absoluteString
                == "https://cdn.debrid.example/dl/abc/file.mkv")
        // A relative Location is read against the source.
        #expect(LinkResolver.target(of: response(307, location: "/dl/x.mkv"), from: source)?.absoluteString == "https://addon.example/dl/x.mkv")
    }

    @Test func aDirectFileIsItsOwnTargetAndAnErrorHasNone() {
        #expect(LinkResolver.target(of: response(206), from: source) == source)
        #expect(LinkResolver.target(of: response(200), from: source) == source)
        #expect(LinkResolver.target(of: response(403), from: source) == nil)
        #expect(LinkResolver.target(of: response(302), from: source) == nil)
    }
}
