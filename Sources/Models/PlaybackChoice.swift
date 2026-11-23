import Foundation

/// What a profile last used to watch a title, so a resume looks like yesterday (ADR 0041).
/// Track titles are the short names shown in the player (« Français », « Anglais (VO) »); `subtitlesOff` wins over
/// `subtitleTitle`.
public struct PlaybackChoice: Codable, Equatable, Sendable {
    public var sourceKey: String?
    public var audioTitle: String?
    public var subtitleTitle: String?
    public var subtitlesOff: Bool?
    public var updatedAt: Date

    public init(sourceKey: String? = nil, audioTitle: String? = nil, subtitleTitle: String? = nil, subtitlesOff: Bool? = nil, updatedAt: Date) {
        self.sourceKey = sourceKey
        self.audioTitle = audioTitle
        self.subtitleTitle = subtitleTitle
        self.subtitlesOff = subtitlesOff
        self.updatedAt = updatedAt
    }
}
