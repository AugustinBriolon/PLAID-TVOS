import Foundation

/// When « Épisode suivant » appears and how full its countdown is (ADR 0054). Pure, so both players share it.
enum UpNext {
    struct Chapter: Equatable {
        let name: String
        /// Seconds from the start of the file.
        let start: Double
    }

    /// Seconds the card takes to fill; the next episode starts when it is full.
    static let countdown: Double = 10
    /// Without a credits chapter, the card appears this long before the end.
    static let fallbackLead: Double = 60

    // Chapter names release groups give the end credits (ED is the anime "ending").
    private static let creditsName = try! NSRegularExpression(
        pattern: #"\b(ending|end credits|credits|outro|ed|g[ée]n[ée]rique( de fin)?|staff roll)\b"#,
        options: .caseInsensitive
    )

    /// Where the end credits start: the last chapter named like credits in the second half, else `fallbackLead`
    /// before the end.
    static func creditsStart(duration: Double, chapters: [Chapter]) -> Double {
        let named = chapters.last { chapter in
            chapter.start >= duration / 2 && creditsName.firstMatch(
                in: chapter.name, range: NSRange(chapter.name.startIndex..., in: chapter.name)
            ) != nil
        }
        return named?.start ?? max(duration - fallbackLead, 0)
    }

    /// 0…1 while the card shows, nil before the credits. It follows the playback clock, so a pause holds it.
    static func progress(currentTime: Double, duration: Double, creditsStart: Double) -> Double? {
        guard duration > 0, currentTime >= creditsStart else { return nil }
        let length = min(countdown, max(duration - creditsStart, 1))
        return min((currentTime - creditsStart) / length, 1)
    }
}
