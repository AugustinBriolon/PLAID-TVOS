import Foundation

/// When « Épisode suivant » appears and how full its countdown is (ADR 0054, ADR 0064). Pure, so both players share it.
enum UpNext {
    struct Chapter: Equatable {
        let name: String
        /// Seconds from the start of the file.
        let start: Double
    }

    /// Seconds the card takes to fill; the next episode starts when it is full.
    static let countdown: Double = 10
    /// Without a credits chapter, the episode counts as seen this long before the end.
    static let fallbackLead: Double = 60
    /// Without credits known to run to the end, the card appears this long before the end and only fills over the
    /// last `countdown` seconds: a guess must never cut the story (ADR 0064).
    static let guessedCardLead: Double = 30

    /// Where the card appears, and whether what follows it is only credits (then it may start the next episode early).
    struct Plan: Equatable {
        let cardAt: Double
        let creditsRunToEnd: Bool
    }

    // Chapter names release groups give the end credits (ED is the anime "ending").
    private static let creditsName = try! NSRegularExpression(
        pattern: #"\b(ending|end credits|credits|outro|ed|g[ée]n[ée]rique( de fin)?|staff roll)\b"#,
        options: .caseInsensitive
    )

    // What may follow the credits without being part of the story: the next episode's preview (« yokoku » in anime).
    private static let previewName = try! NSRegularExpression(
        pattern: #"\b(preview|next episode|next time|yokoku|avant-premi[eè]re|prochain [ée]pisode|bande[- ]annonce)\b"#,
        options: .caseInsensitive
    )

    // A scene inside or after the credits: story, never the credits themselves.
    private static let sceneName = try! NSRegularExpression(
        pattern: #"\b((post|mid|after)[- ]?credits?|stinger|[ée]pilogue|sc[eè]ne post)\b"#,
        options: .caseInsensitive
    )

    private static func matches(_ regex: NSRegularExpression, _ name: String) -> Bool {
        regex.firstMatch(in: name, range: NSRange(name.startIndex..., in: name)) != nil
    }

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
        creditsIndex(duration: duration, chapters: chapters).map { chapters[$0].start } ?? max(duration - fallbackLead, 0)
    }

    private static func creditsIndex(duration: Double, chapters: [Chapter]) -> Int? {
        chapters.lastIndex { $0.start >= duration / 2 && matches(creditsName, $0.name) && !matches(sceneName, $0.name) }
    }

    /// A credits chapter followed by nothing but a preview: the card comes with the credits and fills over ten
    /// seconds. Otherwise (no such chapter, or a scene after the credits) it comes `guessedCardLead` before the end.
    static func plan(duration: Double, chapters: [Chapter]) -> Plan {
        if let index = creditsIndex(duration: duration, chapters: chapters),
           chapters[(index + 1)...].allSatisfy({ matches(previewName, $0.name) }) {
            return Plan(cardAt: chapters[index].start, creditsRunToEnd: true)
        }
        return Plan(cardAt: max(duration - guessedCardLead, 0), creditsRunToEnd: false)
    }

    /// The position to save: the credits count as the end, so the episode is seen and « Reprendre » moves on, even
    /// though 2 or 3 minutes of credits stay under the 90 % « finished » threshold.
    static func savedPosition(currentTime: Double, duration: Double, creditsStart: Double) -> Double {
        duration > 0 && currentTime >= creditsStart ? duration : currentTime
    }

    /// 0…1. Credits running to the end: the seconds actually played since the card appeared, so a viewer who jumps
    /// into the credits still sees it fill for ten seconds, and a pause holds it. Otherwise the last ten seconds of
    /// the file: the next episode never starts before this one is over.
    static func progress(plan: Plan, playedSinceShown: Double, currentTime: Double, duration: Double) -> Double {
        let elapsed = plan.creditsRunToEnd ? playedSinceShown : currentTime - (duration - countdown)
        return min(max(elapsed / countdown, 0), 1)
    }
}
