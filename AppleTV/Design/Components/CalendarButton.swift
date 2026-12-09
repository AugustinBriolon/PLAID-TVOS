import SwiftUI

/// The calendar of releases, an icon and its name: a title-row control (`HeaderControlStyle`) at the end of the « Ma liste »
/// title row.
struct CalendarButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Theme.Spacing.xs) {
                Image(systemName: "calendar")
                Text("Calendrier")
            }
            .headerControl()
        }
        .buttonStyle(HeaderControlStyle())
        .accessibilityLabel("Calendrier des sorties")
        .accessibilityHint("Ouvre le calendrier de votre liste")
    }
}
