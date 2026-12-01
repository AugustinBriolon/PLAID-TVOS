import Foundation

/// The subtitle offset the viewer sets during playback, both players. Positive shows the lines later. Pure.
enum SubtitleDelay {
    static let step: Double = 0.25
    /// Beyond this the subtitles belong to another cut of the film, not to a late track.
    static let limit: Double = 30

    /// The offset after one press, rounded to the step so repeated presses never drift.
    static func moved(_ delay: Double, by steps: Int) -> Double {
        let raw = ((delay + Double(steps) * step) / step).rounded() * step
        return min(max(raw, -limit), limit)
    }

    /// « +0,50 s », « 0 s »: what the panel shows.
    static func title(_ delay: Double) -> String {
        guard abs(delay) >= step / 2 else { return "0 s" }
        let value = abs(delay).formatted(.number.precision(.fractionLength(2)).locale(Locale(identifier: "fr_FR")))
        return "\(delay > 0 ? "+" : "−")\(value) s"
    }

    /// What VoiceOver reads.
    static func spokenValue(_ delay: Double) -> String {
        guard abs(delay) >= step / 2 else { return "Synchronisés" }
        let value = abs(delay).formatted(.number.precision(.fractionLength(0...2)).locale(Locale(identifier: "fr_FR")))
        return "\(value) secondes \(delay > 0 ? "plus tard" : "plus tôt")"
    }

    /// libVLC counts it in microseconds.
    static func microseconds(_ delay: Double) -> Int { Int((delay * 1_000_000).rounded()) }
}
