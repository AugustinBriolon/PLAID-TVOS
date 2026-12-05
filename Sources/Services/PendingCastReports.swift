import Foundation

/// Cast diagnostics the server did not get, kept for the next launch: a cast often ends because the network did, which
/// is when its report cannot leave either (ADR 0060). Lines are already redacted (`CastDiagnostics`).
public struct PendingCastReports: Sendable {
    public static let shared = PendingCastReports(
        file: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("pending-cast-reports.json"))

    /// The newest ones: a phone that never reaches the server must not pile reports up.
    public static let limit = 3
    /// The server keeps a cast report 30 days; one this old no longer helps a tester.
    public static let lifetime: TimeInterval = 7 * 24 * 3600

    private struct Entry: Codable {
        var message: String
        var lines: [String]
        var appVersion: String
        var savedAt: Date
    }

    private let file: URL

    public init(file: URL) {
        self.file = file
    }

    public var count: Int { entries.count }

    public func add(_ report: Report, now: Date = Date()) {
        let entry = Entry(message: report.message, lines: report.lines, appVersion: report.appVersion, savedAt: now)
        write(Array((entries + [entry]).suffix(Self.limit)))
    }

    /// Tries each kept report again; the ones `send` still refuses stay, until they are too old.
    public func resend(now: Date = Date(), send: (Report) async throws -> Void) async {
        var left: [Entry] = []
        for entry in entries where now.timeIntervalSince(entry.savedAt) < Self.lifetime {
            var report = Report(kind: .cast, message: entry.message)
            report.lines = entry.lines
            // The build that cast, not the one that sends.
            report.appVersion = entry.appVersion
            do { try await send(report) } catch { left.append(entry) }
        }
        write(left)
    }

    private var entries: [Entry] {
        (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([Entry].self, from: $0) } ?? []
    }

    private func write(_ entries: [Entry]) {
        guard !entries.isEmpty else {
            try? FileManager.default.removeItem(at: file)
            return
        }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(entries).write(to: file, options: .atomic)
    }
}
