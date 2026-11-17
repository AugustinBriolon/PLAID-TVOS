#if os(tvOS)
import TVServices
#endif

/// Tells the system the Top Shelf content changed, so it reloads "Reprendre la lecture" (ADR 0015).
enum TopShelfRefresher {
    static func refresh() {
        // The Top Shelf exists on Apple TV only.
        #if os(tvOS)
        TVTopShelfContentProvider.topShelfContentDidChange()
        #endif
    }
}
