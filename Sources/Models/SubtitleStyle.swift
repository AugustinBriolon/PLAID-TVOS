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

    public var size: SubtitleSize
    public var hasBackground: Bool

    public init(size: SubtitleSize = .medium, hasBackground: Bool = false) {
        self.size = size
        self.hasBackground = hasBackground
    }

    /// Picture height divided by this is the height of one line (libVLC's `freetype-rel-fontsize`):
    /// a larger divisor draws smaller text. libVLC's own default, 16, filled a third of the picture with two lines.
    public func lineDivisor(on screen: Screen) -> Int {
        switch (screen, size) {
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
    public var backgroundOpacity: Int { hasBackground ? 150 : 0 }

    /// libVLC options for the text renderer. They only exist at the library level, so the player is created with them.
    public func rendererOptions(on screen: Screen) -> [String] {
        [
            "--freetype-rel-fontsize=\(lineDivisor(on: screen))",
            "--freetype-background-opacity=\(backgroundOpacity)",
            "--freetype-background-color=0",
        ]
    }
}
