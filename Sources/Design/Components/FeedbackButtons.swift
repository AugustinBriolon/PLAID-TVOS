import SwiftUI

/// "J'aime" / "Je n'aime pas" for a title (ADR 0031): the same pair in a poster's long-press menu and on the
/// title page, on Apple TV and iPhone. The caller gives them their button and label style.
struct FeedbackButtons: View {
    let item: MediaItem
    /// Other ids the same title is known under (TMDB and IMDb), so an opinion given elsewhere is found.
    var aliases: [String] = []
    @Environment(LibraryStore.self) private var library

    private var current: FeedbackEntry? {
        let ids = [item.id] + aliases
        return library.feedbackEntries.first { ids.contains($0.id) }
    }

    var body: some View {
        button(.liked, title: "J’aime", symbol: "hand.thumbsup")
        button(.disliked, title: "Je n’aime pas", symbol: "hand.thumbsdown")
    }

    private func button(_ value: TitleFeedback, title: String, symbol: String) -> some View {
        let isOn = current?.value == value
        return Button(title, systemImage: isOn ? "\(symbol).fill" : symbol) {
            library.setFeedback(value, for: current?.item ?? item)
        }
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
