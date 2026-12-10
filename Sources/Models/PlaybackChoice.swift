import Foundation

/// What a profile last used to watch a title, so a resume looks like yesterday (ADR 0041).
/// Track titles are the short names shown in the player (« Français », « Anglais (VO) »); `subtitlesOff` wins over
/// `subtitleTitle`. A series also keeps the last episode's choice under its own id, so the next episode resumed
/// starts with the same release group and tracks.
public struct PlaybackChoice: Codable, Equatable, Sendable {
    public var sourceKey: String?
    /// The source's release group (Stremio's `bingeGroup`); added after 1.4, absent from older saved choices.
    public var bingeGroup: String?
    public var audioTitle: String?
    public var subtitleTitle: String?
    public var subtitlesOff: Bool?
    public var updatedAt: Date

    public init(sourceKey: String? = nil, bingeGroup: String? = nil, audioTitle: String? = nil, subtitleTitle: String? = nil,
                subtitlesOff: Bool? = nil, updatedAt: Date) {
        self.sourceKey = sourceKey
        self.bingeGroup = bingeGroup
        self.audioTitle = audioTitle
        self.subtitleTitle = subtitleTitle
        self.subtitlesOff = subtitlesOff
        self.updatedAt = updatedAt
    }

    /// This episode's choice, its gaps filled by the series' latest one. The source itself is never carried over:
    /// another episode is another file.
    public func filled(from series: PlaybackChoice?) -> PlaybackChoice {
        guard let series else { return self }
        var merged = self
        merged.bingeGroup = bingeGroup ?? series.bingeGroup
        if audioTitle == nil { merged.audioTitle = series.audioTitle }
        if subtitlesOff == nil, subtitleTitle == nil {
            merged.subtitlesOff = series.subtitlesOff
            merged.subtitleTitle = series.subtitleTitle
        }
        return merged
    }
}
