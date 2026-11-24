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

    private static let openingName = try! NSRegularExpression(
        pattern: #"\b(opening|op|intro|g[ée]n[ée]rique( de d[ée]but)?)\b"#,
        options: .caseInsensitive
    )
    /// Longer than this, a chapter named « Intro » is a cold open, not a title sequence.
    static let longestOpening: Double = 240

    /// The opening title sequence to offer to skip: a chapter named like one in the first half, up to where the next
    /// chapter starts. Nil when the file has none.
    static func opening(duration: Double, chapters: [Chapter]) -> Range<Double>? {
        for (index, chapter) in chapters.enumerated() where chapter.start < duration / 2 {
            guard openingName.firstMatch(in: chapter.name, range: NSRange(chapter.name.startIndex..., in: chapter.name)) != nil,
                  index + 1 < chapters.count else { continue }
            let end = chapters[index + 1].start
            if end > chapter.start, end - chapter.start <= longestOpening { return chapter.start..<end }
        }
        return nil
    }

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

    /// The position to save: the credits count as the end, so the episode is seen and « Reprendre » moves on, even
    /// though 2 or 3 minutes of credits stay under the 90 % « finished » threshold.
    static func savedPosition(currentTime: Double, duration: Double, creditsStart: Double) -> Double {
        duration > 0 && currentTime >= creditsStart ? duration : currentTime
    }

    /// 0…1 from the seconds actually played since the card appeared. Not the position in the episode: a viewer who
    /// jumps into the credits still sees the card fill for ten seconds, and a pause holds it.
    static func progress(playedSinceShown: Double) -> Double {
        min(max(playedSinceShown / countdown, 0), 1)
    }
}
