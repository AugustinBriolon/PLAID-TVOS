import Foundation

/// How large embedded text subtitles are drawn. Relative to the picture, so one choice holds on every screen.
public enum SubtitleSize: String, CaseIterable, Codable, Sendable {
    case small, medium, large

    public var title: String {
        switch self {
        case .small: "Petite"
        case .medium: "Moyenne"
        case .large: "Grande"
        }
    }
}

/// The two things a viewer may change about subtitles: their size and a band behind them.
public struct SubtitleStyle: Equatable, Sendable {
    /// The kind of screen decides the starting size: a television is watched from across the room,
    /// a phone at arm's length.
    public enum Screen: Sendable { case television, tablet, phone }

    /// The caption style chosen in the system's Accessibility settings, when the viewer prefers it to Plaid's.
    public struct System: Equatable, Sendable {
        /// 0xRRGGBB.
        public var textColor: Int
        public var textOpacity: Double
        public var backgroundColor: Int
        public var backgroundOpacity: Double
        /// 1 is the system's normal size; 0.5…2 in practice.
        public var relativeSize: Double

        public init(textColor: Int, textOpacity: Double, backgroundColor: Int, backgroundOpacity: Double, relativeSize: Double) {
            self.textColor = textColor
            self.textOpacity = textOpacity
            self.backgroundColor = backgroundColor
            self.backgroundOpacity = backgroundOpacity
            self.relativeSize = relativeSize
        }
    }

    public var size: SubtitleSize
    public var hasBackground: Bool
    /// Overrides size and band when set.
    public var system: System?

    public init(size: SubtitleSize = .medium, hasBackground: Bool = false, system: System? = nil) {
        self.size = size
        self.hasBackground = hasBackground
        self.system = system
    }

    /// Picture height divided by this is the height of one line (libVLC's `freetype-rel-fontsize`):
    /// a larger divisor draws smaller text. libVLC's own default, 16, filled a third of the picture with two lines.
    public func lineDivisor(on screen: Screen) -> Int {
        if let system {
            // The system size scales the medium line; a larger size is a smaller divisor.
            let medium = SubtitleStyle(size: .medium).lineDivisor(on: screen)
            return min(max(Int((Double(medium) / max(system.relativeSize, 0.25)).rounded()), 10), 40)
        }
        return switch (screen, size) {
        case (.television, .small): 28
        case (.television, .medium): 24
        case (.television, .large): 20
        case (.tablet, .small): 26
        case (.tablet, .medium): 22
        case (.tablet, .large): 18
        case (.phone, .small): 24
        case (.phone, .medium): 20
        case (.phone, .large): 16
        }
    }

    /// Opacity of the band behind the text, out of 255.
    public var backgroundOpacity: Int {
        if let system { return Self.byte(system.backgroundOpacity) }
        return hasBackground ? 150 : 0
    }

    /// libVLC options for the text renderer. They only exist at the library level, so the player is created with them.
    public func rendererOptions(on screen: Screen) -> [String] {
        var options = [
            "--freetype-rel-fontsize=\(lineDivisor(on: screen))",
            "--freetype-background-opacity=\(backgroundOpacity)",
            "--freetype-background-color=\(system?.backgroundColor ?? 0)",
        ]
        if let system {
            options += ["--freetype-color=\(system.textColor)", "--freetype-opacity=\(Self.byte(system.textOpacity))"]
        }
        return options
    }

    private static func byte(_ fraction: Double) -> Int { Int((min(max(fraction, 0), 1) * 255).rounded()) }
}
