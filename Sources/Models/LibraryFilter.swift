import Foundation

/// The titles of a list a query names: those holding it, punctuation and accents aside (« spiderman » keeps
/// « Spider-Man : No Way Home »); when none does, those starting with a close spelling (« spiederman »).
public enum LibraryFilter {
    public static func matching(_ items: [MediaItem], query: String) -> [MediaItem] {
        let wanted = QueryCorrection.compact(query)
        guard !wanted.isEmpty else { return items }
        let holding = items.filter { QueryCorrection.compact($0.name).contains(wanted) }
        guard holding.isEmpty, wanted.count >= 4 else { return holding }
        return items.filter { item in
            QueryCorrection.leadingWords(of: item.name).contains { QueryCorrection.similarity(wanted, $0) >= QueryCorrection.threshold }
        }
    }
}
