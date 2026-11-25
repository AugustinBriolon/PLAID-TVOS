import MetricKit

/// Sends the crashes iOS recorded (MetricKit delivers them at a later launch) to the Worker (ADR 0055).
final class CrashReporter: NSObject, MXMetricManagerSubscriber {
    static let shared = CrashReporter()

    func start() { MXMetricManager.shared.add(self) }

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        let reports = payloads.flatMap { $0.crashDiagnostics ?? [] }.map(Self.report)
        Task { @MainActor in
            // Best effort: a crash report that cannot be sent is dropped, the viewer is never bothered.
            for report in reports { try? await AuthService.shared.send(report, platform: "ios") }
        }
    }

    private static func report(_ crash: MXCrashDiagnostic) -> Report {
        var parts: [String] = []
        if let type = crash.exceptionType { parts.append("exception \(type)") }
        if let code = crash.exceptionCode { parts.append("code \(code)") }
        if let signal = crash.signal { parts.append("signal \(signal)") }
        if let reason = crash.terminationReason { parts.append(reason) }
        var report = Report(kind: .crash, message: parts.isEmpty ? "Plantage" : parts.joined(separator: " · "))
        report.frames = Report.frames(fromCallStackTree: crash.callStackTree.jsonRepresentation())
        report.appVersion = "\(crash.applicationVersion) (\(crash.metaData.applicationBuildVersion))"
        report.device = crash.metaData.deviceType
        report.os = crash.metaData.osVersion
        return report
    }
}
