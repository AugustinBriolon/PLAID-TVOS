import Foundation

/// A bug report, an idea or a crash report sent to the Worker's `POST /api/reports` (ADR 0055).
public struct Report: Equatable, Sendable {
    public enum Kind: String, Sendable { case bug, idea, crash, cast }

    public var kind: Kind
    public var message: String
    /// Answer wanted at the account's e-mail address.
    public var wantsReply = false
    /// A crash's call stack, innermost call first.
    public var frames: [String] = []
    /// A cast diagnostic's lines, already redacted (`CastDiagnostics`).
    public var lines: [String] = []
    /// Where it was written, or where it crashed: an earlier build's crash is reported by the next launch.
    public var appVersion = Report.currentAppVersion
    public var device = ""
    public var os = ""

    public init(kind: Kind, message: String, wantsReply: Bool = false) {
        self.kind = kind
        self.message = message
        self.wantsReply = wantsReply
    }

    /// "1.1 (202611251040)"
    public static var currentAppVersion: String {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] as? String ?? "?") (\(info?["CFBundleVersion"] as? String ?? "?"))"
    }

    public func body(platform: String) -> [String: Any] {
        var body: [String: Any] = [
            "kind": kind.rawValue, "message": message, "wantsReply": wantsReply,
            "platform": platform, "appVersion": appVersion, "device": device, "os": os
        ]
        if !frames.isEmpty { body["frames"] = frames }
        if !lines.isEmpty { body["lines"] = lines }
        return body
    }

    // MARK: - Crash call stacks

    /// The server keeps 20 lines.
    static let maxFrames = 20

    /// The crashed thread of a MetricKit call stack tree (`MXCallStackTree.jsonRepresentation()`), one line per call:
    /// "PlaidMobile +0x1a2b3c". Not symbolicated: the build's dSYM turns the offsets into names.
    /// A long stack keeps both ends: the crash site and the code that led there.
    public static func frames(fromCallStackTree data: Data) -> [String] {
        guard let tree = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let stacks = tree["callStacks"] as? [[String: Any]] else { return [] }
        let crashed = stacks.first { $0["threadAttributed"] as? Bool == true } ?? stacks.first
        var frame = (crashed?["callStackRootFrames"] as? [[String: Any]])?.first
        var lines: [String] = []
        while let current = frame {
            let binary = current["binaryName"] as? String ?? "?"
            let offset = (current["offsetIntoBinaryTextSegment"] as? NSNumber)?.uint64Value ?? 0
            lines.append("\(binary) +0x\(String(offset, radix: 16))")
            frame = (current["subFrames"] as? [[String: Any]])?.first
        }
        guard lines.count > maxFrames else { return lines }
        let head = maxFrames / 2 + 1
        return lines.prefix(head) + ["…"] + lines.suffix(maxFrames - head - 1)
    }
}
