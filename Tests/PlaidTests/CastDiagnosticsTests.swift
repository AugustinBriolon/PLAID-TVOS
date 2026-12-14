import Foundation
import Testing
@testable import Plaid

struct CastDiagnosticsTests {
    private func diagnostics(capacity: Int = 1500) -> CastDiagnostics {
        CastDiagnostics(file: FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).txt"),
                        capacity: capacity)
    }

    @Test func aSourceURLKeepsOnlyItsHost() {
        let line = "chromecast: LOAD https://real-debrid.example/d/SECRETKEY123/film.mkv?token=abc failed"
        let redacted = CastDiagnostics.redact(line)
        #expect(redacted == "chromecast: LOAD https://real-debrid.example/… failed")
        #expect(!redacted.contains("SECRETKEY123"))
        #expect(!redacted.contains("token"))
    }

    @Test func theCastServerAddressStaysReadable() {
        #expect(CastDiagnostics.redact("serving http://192.168.1.12:8010/stream") == "serving http://192.168.1.12:8010/…")
        #expect(CastDiagnostics.redact("tv at http://192.168.1.40:8009") == "tv at http://192.168.1.40:8009")
    }

    @Test func castModulesKeepTheirDebugLinesOthersOnlyTheirProblems() {
        #expect(CastDiagnostics.keeps(module: "chromecast", level: 3))
        #expect(CastDiagnostics.keeps(module: "transcode", level: 3))
        #expect(!CastDiagnostics.keeps(module: "mkv", level: 3))
        #expect(CastDiagnostics.keeps(module: "mkv", level: 1))
        #expect(CastDiagnostics.keeps(module: "avcodec", level: 0))
    }

    @Test func onlyTheNewestLinesAreKept() {
        let log = diagnostics(capacity: 2)
        log.note("one")
        log.record(module: "mkv", level: 3, message: "dropped: not a cast line")
        log.note("two")
        log.note("three")
        #expect(!log.text.contains("one"))
        #expect(log.text.contains("two") && log.text.contains("three"))
        #expect(!log.text.contains("dropped"))
    }

    @Test func theExportedFileStartsWithItsHeaderAndIsRedacted() throws {
        let log = diagnostics()
        log.beginSession()
        log.record(module: "chromecast", level: 0, message: "Media load failed for https://cdn.example/key/a.mkv")
        let text = try String(contentsOf: log.write(header: "Plaid 1.3"), encoding: .utf8)
        #expect(text.hasPrefix("Plaid 1.3\n\n"))
        #expect(text.contains("[chromecast] Media load failed for https://cdn.example/…"))
        #expect(!text.contains("key/a.mkv"))
    }

    @Test func aCastSessionHoldsOnlyItsOwnLinesAndIsHandedOverOnce() {
        let log = diagnostics()
        log.note("earlier cast")
        log.beginSession()
        log.note("cast to « Salon »")
        log.record(module: "chromecast", level: 0, message: "Media load failed")
        let sent = log.endSession()
        #expect(sent.count == 2)
        #expect(!sent.joined().contains("earlier cast"))
        #expect(log.endSession().isEmpty)
        #expect(log.text.contains("earlier cast"), "the export file keeps every cast")
    }

    @Test func aLongCastKeepsItsFirstAndLastLinesAndSaysHowManyItLeftOut() {
        let log = diagnostics()
        log.beginSession()
        let extra = 5
        for index in 0..<(CastDiagnostics.sessionCapacity + extra) { log.note("line \(index)") }
        let sent = log.endSession()
        #expect(sent.count == CastDiagnostics.sessionCapacity)
        #expect(sent.first?.hasSuffix("### line 0") == true, "what was cast, and to what, is said first")
        #expect(sent[CastDiagnostics.sessionHead].hasSuffix("### … \(extra + 1) lines left out"))
        #expect(sent.last?.hasSuffix("### line \(CastDiagnostics.sessionCapacity + extra - 1)") == true)
    }

    @Test func aLineThatKeepsComingBackIsKeptTwiceThenCounted() {
        let log = diagnostics()
        log.beginSession()
        for _ in 0..<50 { log.record(module: "libvlc", level: 1, message: "Ignoring ALPN request") }
        log.note("phase playing")
        let sent = log.endSession()
        #expect(sent.count == CastDiagnostics.repeatsKept + 2)
        #expect(sent.last?.contains("repeated 50 times: [libvlc] Ignoring ALPN request") == true)
    }

    @Test func aRequestLineKeepsItsMethodOnly() {
        let line = "[http] outgoing request: GET /6cc10bc4/0HuAbQs2vHyudKEY/playback/eyJtYWduZXQi HTTP/1.1  Host: addon.example"
        let redacted = CastDiagnostics.redact(line)
        #expect(redacted == "[http] outgoing request: GET /… HTTP/1.1  Host: addon.example")
        #expect(CastDiagnostics.redact("stream: GET segment12.m4s bytes=0- → found") == "stream: GET segment12.m4s bytes=0- → found")
    }

    @Test func aLibVLCRequestKeepsTheHeadersThatMatter() {
        let response = "incoming response: HTTP/1.1 206 Partial Content  Server: nginx  Date: Sat, 05 Dec 2026 12:28:01 GMT  Content-Type: application/octet-stream  Content-Length: 52553  Last-Modified: Wed, 13 May 2026  Connection: keep-alive"
        #expect(CastDiagnostics.compactHTTP(response)
                == "incoming response: HTTP/1.1 206 Partial Content  Content-Type: application/octet-stream  Content-Length: 52553")
        let request = "outgoing request: GET /dl?file=abc HTTP/1.1  Host: cdn.example  Accept: */*  User-Agent: VLC/3.0.23  Range: bytes=0-"
        #expect(CastDiagnostics.compactHTTP(request) == "outgoing request: GET /dl?file=abc HTTP/1.1  Host: cdn.example  Range: bytes=0-")
        #expect(CastDiagnostics.compactHTTP("connection failed") == "connection failed")
    }

    @Test func onlyTheFirstRequestsToTheFilmsServerAreKept() {
        let log = diagnostics()
        log.beginSession()
        for index in 0..<40 { log.record(module: "http", level: 3, message: "outgoing request: GET /f HTTP/1.1  Range: bytes=\(index)-") }
        log.record(module: "http", level: 1, message: "connection failed")
        let sent = log.endSession()
        #expect(sent.count == CastDiagnostics.sourceRequestsKept + 2)
        #expect(sent.contains { $0.hasSuffix("[http] connection failed") }, "a warning is never left out")
        #expect(sent.contains { $0.hasSuffix("### … \(40 - CastDiagnostics.sourceRequestsKept) lines left out") })
    }

    @Test func warningsLibVLCPrintsAtEveryStartAreLeftOut() {
        let log = diagnostics()
        log.beginSession()
        log.record(module: "libvlc", level: 1, message: "option marq-color does not exist")
        log.record(module: "libvlc", level: 1, message: "cannot add user audio meter \"ebur128\" (skipped)")
        log.record(module: "libvlc", level: 1, message: "cannot continue streaming due to errors with codec subt")
        #expect(log.endSession().count == 1)
    }

    @Test func aCodecNumberReadsAsItsFourLetters() {
        #expect(CastDiagnostics.fourCC(0x3436_3268) == "h264")
        #expect(CastDiagnostics.fourCC(0x6376_6568) == "hevc")
        #expect(CastDiagnostics.fourCC(0x2033_6361) == "ac3")
        #expect(CastDiagnostics.fourCC(0) == "0")
    }

    @Test func theMediaServerReadsWhoAsks() throws {
        let head = Data("GET /abc/segment3.m4s HTTP/1.1\r\nHost: 192.168.1.12:50123\r\nUser-Agent: Mozilla/5.0 (X11; Linux aarch64) CrKey/1.56\r\nRange: bytes=0-99".utf8)
        let request = try #require(HTTPRequestHead(head))
        #expect(request.userAgent == "Mozilla/5.0 (X11; Linux aarch64) CrKey/1.56")
        #expect(request.range == "bytes=0-99")
    }

    @Test func aReportThatCouldNotLeaveIsSentAtTheNextLaunch() async {
        let pending = PendingCastReports(file: FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).json"))
        for index in 0..<(PendingCastReports.limit + 1) {
            var report = Report(kind: .cast, message: "Cast \(index)")
            report.lines = ["line \(index)"]
            report.appVersion = "1.3 (1)"
            pending.add(report)
        }
        #expect(pending.count == PendingCastReports.limit, "the newest ones only")

        struct Offline: Error {}
        await pending.resend { _ in throw Offline() }
        #expect(pending.count == PendingCastReports.limit, "still offline: nothing is lost")

        var sent: [Report] = []
        await pending.resend { sent.append($0) }
        #expect(sent.map(\.message) == ["Cast 1", "Cast 2", "Cast 3"])
        #expect(sent.first?.lines == ["line 1"] && sent.first?.appVersion == "1.3 (1)" && sent.first?.kind == .cast)
        #expect(pending.count == 0)
    }

    @Test func aReportTooOldIsDropped() async {
        let pending = PendingCastReports(file: FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).json"))
        pending.add(Report(kind: .cast, message: "old"), now: Date(timeIntervalSinceNow: -PendingCastReports.lifetime - 60))
        var sent = 0
        await pending.resend { _ in sent += 1 }
        #expect(sent == 0 && pending.count == 0)
    }

    @Test func aSentLineFitsTheServerLimit() {
        let log = diagnostics()
        log.beginSession()
        log.record(module: "chromecast", level: 0, message: String(repeating: "x", count: 1000))
        #expect(log.endSession().allSatisfy { $0.count <= CastDiagnostics.sessionLineLength })
    }

    @Test func aCastReportCarriesItsLines() {
        var report = Report(kind: .cast, message: "Cast « Salon »")
        report.lines = ["a", "b"]
        let body = report.body(platform: "ios")
        #expect(body["kind"] as? String == "cast")
        #expect(body["lines"] as? [String] == ["a", "b"])
    }

    @Test func anAirPlayFailureSaysWhichStepFailed() {
        #expect(AirPlayVideoFailure.conversion("ConversionTimedOut()").summary == "conversion failed: ConversionTimedOut()")
        #expect(AirPlayVideoFailure.playerRefused("AVFoundationErrorDomain -11800").summary
                == "player refused the stream: AVFoundationErrorDomain -11800")
        #expect(AirPlayVideoFailure.pictureNotTaken(afterSeconds: 8).summary == "TV did not take the picture within 8 s")
    }

    @Test func anAirPlayFailureKeepsOnlyTheHostOfTheStream() {
        let log = diagnostics()
        log.beginSession()
        let error = "CoreMediaErrorDomain -12938; log CoreMediaErrorDomain 404 http://192.168.1.12:50123/ABC-DEF/playlist.m3u8"
        log.note(AirPlayVideoFailure.playerRefused(error).summary)
        let sent = log.endSession().joined()
        #expect(sent.contains("404 http://192.168.1.12:50123/…"))
        #expect(!sent.contains("ABC-DEF"))
    }

    @Test func libVLCLinesOutsideACastAreDropped() {
        let log = diagnostics()
        log.record(module: "chromecast", level: 0, message: "before the cast")
        log.beginSession()
        log.record(module: "chromecast", level: 0, message: "during the cast")
        _ = log.endSession()
        log.record(module: "chromecast", level: 0, message: "after the cast")
        #expect(log.text.contains("during the cast"))
        #expect(!log.text.contains("before the cast") && !log.text.contains("after the cast"))
    }

    @Test func aLateBeatSaysTheProcessWasFrozen() {
        let log = diagnostics()
        log.beginSession()
        let start = Date().addingTimeInterval(1)
        log.beat(at: start)
        log.beat(at: start.addingTimeInterval(1))
        #expect(!log.text.contains("frozen"))
        log.beat(at: start.addingTimeInterval(25))
        #expect(log.endSession().contains { $0.hasSuffix("### process frozen 24 s") })
    }

    @Test func beatsOutsideACastSayNothing() {
        let log = diagnostics()
        log.beat(at: Date())
        log.beat(at: Date().addingTimeInterval(60))
        #expect(log.text.isEmpty)
    }
}
