import Foundation

/// The names the search can correct a typo to (ADR 0070): the best-known films, series and people, carried by the app
/// (`Sources/Resources/SearchIndex.tsv`, built by `scripts/search-index/build.py`). TMDB matches words, not spellings,
/// so « hunnger game » finds nothing there; here it is two letters away from « Hunger Games ».
public struct SearchIndex: Sendable {
    private struct Entry: Sendable {
        let key: [UInt8]
        let display: String
        let popularity: Double
    }

    /// Spellings by length, so a query only meets those of about its own length.
    private let byLength: [Int: [Entry]]
    private let known: Set<[UInt8]>

    /// The index shipped with the app, read once, on the first misspelt search (off the main thread: `MediaService`).
    public static let bundled: SearchIndex? = {
        guard let url = Bundle.main.url(forResource: "SearchIndex", withExtension: "tsv"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        let rows = text.split(separator: "\n").compactMap { line -> (String, Double)? in
            let parts = line.split(separator: "\t", maxSplits: 1)
            guard parts.count == 2, let popularity = Double(parts[0]) else { return nil }
            return (String(parts[1]), popularity)
        }
        return SearchIndex(names: rows)
    }()

    /// Every name gives its spellings: each of its words, and its first one, two and three words run together
    /// (« Spider-Man : No Way Home » → « spider », « man », « spiderman », « spidermanno »…), each shown as written.
    public init(names: [(name: String, popularity: Double)]) {
        var best: [[UInt8]: Entry] = [:]
        func add(_ display: String, _ popularity: Double) {
            let key = Array(QueryCorrection.compact(display).utf8)
            guard key.count >= 3 else { return }
            // One spelling, several ways to write it (« The Hunger Games », « Hunger Games »): the best known, then the
            // shortest, which is the one without the article.
            if let kept = best[key], kept.popularity > popularity || (kept.popularity == popularity && kept.display.count <= display.count) {
                return
            }
            best[key] = Entry(key: key, display: display, popularity: popularity)
        }
        for (name, popularity) in names {
            for start in QueryCorrection.leadingWords(of: name).prefix(3) { add(start, popularity) }
            for word in name.split(whereSeparator: { !$0.isLetter && !$0.isNumber }) { add(String(word), popularity) }
        }
        byLength = Dictionary(grouping: best.values, by: \.key.count)
        known = Set(best.keys)
    }

    /// What a misspelt query most likely meant, or nil when it is spelt as a known name or nothing is close.
    /// The whole query first (« hunnger game » → « Hunger Games »), then word by word (« the hunnger » → « the Hunger »).
    public func correct(_ query: String) -> String? {
        let whole = Array(QueryCorrection.compact(query).utf8)
        guard whole.count >= 4, !known.contains(whole) else { return nil }
        if let match = closest(to: whole) { return match }
        var changed = false
        let words = query.split(separator: " ").map { word -> String in
            let key = Array(QueryCorrection.compact(String(word)).utf8)
            guard key.count >= 4, !known.contains(key), let match = closest(to: key) else { return String(word) }
            changed = true
            return match
        }
        return changed ? words.joined(separator: " ") : nil
    }

    /// The known spelling nearest to `key`: one edit away for short words, two from seven letters, three from twelve;
    /// the closest first, the best known on a tie.
    private func closest(to key: [UInt8]) -> String? {
        let allowed = key.count >= 12 ? 3 : key.count >= 7 ? 2 : 1
        var found: (entry: Entry, distance: Int)?
        for length in (key.count - allowed)...(key.count + allowed) {
            for entry in byLength[length] ?? [] {
                let limit = found?.distance ?? allowed
                guard let distance = Self.distance(key, entry.key, atMost: limit) else { continue }
                if distance < (found?.distance ?? .max) || (distance == found?.distance && entry.popularity > (found?.entry.popularity ?? 0)) {
                    found = (entry, distance)
                }
            }
        }
        return found?.entry.display
    }

    /// Edit distance with swaps of two neighbours, or nil as soon as it must exceed `limit`.
    static func distance(_ lhs: [UInt8], _ rhs: [UInt8], atMost limit: Int) -> Int? {
        guard abs(lhs.count - rhs.count) <= limit else { return nil }
        var beforePrevious = [Int](repeating: 0, count: rhs.count + 1)
        var previous = Array(0...rhs.count)
        var current = [Int](repeating: 0, count: rhs.count + 1)
        for row in 1...max(lhs.count, 1) where !lhs.isEmpty {
            current[0] = row
            var rowBest = row
            for column in 1...max(rhs.count, 1) where !rhs.isEmpty {
                let cost = lhs[row - 1] == rhs[column - 1] ? 0 : 1
                var value = min(previous[column] + 1, current[column - 1] + 1, previous[column - 1] + cost)
                if row > 1, column > 1, lhs[row - 1] == rhs[column - 2], lhs[row - 2] == rhs[column - 1] {
                    value = min(value, beforePrevious[column - 2] + 1)
                }
                current[column] = value
                rowBest = min(rowBest, value)
            }
            if rowBest > limit { return nil }
            (beforePrevious, previous, current) = (previous, current, beforePrevious)
        }
        let result = lhs.isEmpty ? rhs.count : previous[rhs.count]
        return result <= limit ? result : nil
    }
}
