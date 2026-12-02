import Foundation

/// Understands a misspelt search, as streaming apps do: « spiederman » is « Spider-Man », « christofer nolan » is
/// « Christopher Nolan ». TMDB matches words, not spellings, so a misspelt query finds nothing; shorter queries built
/// from it (`probes`) do, and the name among their answers closest to what was typed (`best`) is the correction.
/// Shortcut: a typo in the first three letters of a one-word query is not caught (every probe keeps them).
public enum QueryCorrection {
    /// A candidate must be at least this close to the query to replace it (1 is the same spelling).
    static let threshold = 0.75

    /// Folded, letters and digits only, a leading article dropped: « Le Spider-Man » → « spiderman ».
    public static func compact(_ text: String) -> String {
        let words = SearchResults.fold(text).split(whereSeparator: { $0 == " " })
        let kept = words.count > 1 && ["le", "la", "les", "the", "l"].contains(String(words[0])) ? words.dropFirst() : words[...]
        let joined = kept.joined(separator: " ")
        // « l'odyssee »: the article is glued to the word.
        let unglued = joined.hasPrefix("l'") || joined.hasPrefix("l’") ? String(joined.dropFirst(2)) : joined
        return String(unglued.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(Character.init))
    }

    /// How close two spellings are, from 0 to 1: one minus the edit distance (a swap of two neighbours counts once) over
    /// the longer compact length.
    public static func similarity(_ lhs: String, _ rhs: String) -> Double {
        let left = Array(compact(lhs)), right = Array(compact(rhs))
        let longest = max(left.count, right.count)
        guard longest > 0 else { return 1 }
        return 1 - Double(editDistance(left, right)) / Double(longest)
    }

    /// Up to three shorter queries TMDB can answer although the typed one is misspelt. One word: its start, longest
    /// first. Several words: each word on its own, longest first.
    public static func probes(for query: String) -> [String] {
        let words = SearchResults.fold(query).split(whereSeparator: { $0 == " " }).map(String.init).filter { compact($0).count >= 3 }
        guard compact(query).count >= 4 else { return [] }
        if words.count > 1 {
            return Array(words.sorted { $0.count > $1.count }.prefix(3))
        }
        let word = compact(query)
        let lengths = [word.count - 2, 4, 3].filter { $0 >= 3 && $0 < word.count }
        var seen = Set<Int>()
        return lengths.filter { seen.insert($0).inserted }.map { String(word.prefix($0)) }
    }

    /// The name the query most likely meant, among names TMDB returned for the probes: the closest start of a name
    /// (« Harry Potter » out of « Harry Potter à l'école des sorciers »), if close enough and not the query itself.
    /// Ties keep the shorter name (« Christopher Nolan », not « The Christopher Nolan », the start of a film named after
    /// him), then the first one, which is TMDB's best answer.
    public static func best(for query: String, among names: [String]) -> String? {
        let wanted = compact(query)
        guard wanted.count >= 4 else { return nil }
        var found: (name: String, score: Double)?
        for name in names {
            for start in leadingWords(of: name) {
                let score = similarity(wanted, start)
                if score > (found?.score ?? 0) || (score == found?.score && start.count < (found?.name.count ?? 0)) {
                    found = (start, score)
                }
            }
        }
        guard let found, found.score >= threshold, compact(found.name) != wanted else { return nil }
        return found.name
    }

    /// « Spider-Man : No Way Home » → « Spider-Man », « Spider-Man : No », …, the whole name; trailing punctuation
    /// dropped so the correction reads as a query.
    static func leadingWords(of name: String) -> [String] {
        let words = name.split(separator: " ")
        return words.indices.map { end in
            words[...end].joined(separator: " ").trimmingCharacters(in: .punctuationCharacters.union(.whitespaces))
        }.filter { !$0.isEmpty }
    }

    /// Optimal string alignment distance: insertions, deletions, substitutions and swaps of two neighbours.
    static func editDistance(_ lhs: [Character], _ rhs: [Character]) -> Int {
        if lhs.isEmpty { return rhs.count }
        if rhs.isEmpty { return lhs.count }
        var table = Array(repeating: Array(repeating: 0, count: rhs.count + 1), count: lhs.count + 1)
        for row in 0...lhs.count { table[row][0] = row }
        for column in 0...rhs.count { table[0][column] = column }
        for row in 1...lhs.count {
            for column in 1...rhs.count {
                let cost = lhs[row - 1] == rhs[column - 1] ? 0 : 1
                table[row][column] = min(table[row - 1][column] + 1, table[row][column - 1] + 1, table[row - 1][column - 1] + cost)
                if row > 1, column > 1, lhs[row - 1] == rhs[column - 2], lhs[row - 2] == rhs[column - 1] {
                    table[row][column] = min(table[row][column], table[row - 2][column - 2] + 1)
                }
            }
        }
        return table[lhs.count][rhs.count]
    }
}
