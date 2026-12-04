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

    @Test func aCastSessionKeepsItsLastLinesOnly() {
        let log = diagnostics()
        log.beginSession()
        for index in 0..<(CastDiagnostics.sessionCapacity + 5) { log.note("line \(index)") }
        let sent = log.endSession()
        #expect(sent.count == CastDiagnostics.sessionCapacity)
        #expect(sent.first?.hasSuffix("### line 5") == true)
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
}
