import SwiftUI

/// « Calendrier des sorties » on iPhone (ADR 0073): a compact month on top, the month's releases as a list under it.
/// The month is the index (a dot under each day with a release, a tap scrolls the list to it); the list is the content
/// (each release with its picture, one tap from its page). Nothing else: no cards in the grid, no sheet over a sheet.
struct MobileReleaseCalendar: View {
    let entries: [CalendarEntry]
    let isLoading: Bool
    let missingCount: Int

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openTitle) private var openTitle
    /// The month on screen. Written to turn the pages (arrows, « Aujourd'hui »), read as the finger pages through them:
    /// one source of truth, and its first value is where the pages open, with no scroll to do.
    @State private var scrolledMonth: Date?
    @State private var selected: Date?
    /// The releases grouped by day and month, rebuilt only when they change (not on every page turned).
    @State private var index: ReleaseCalendar.Index
    @Environment(LibraryStore.self) private var library
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let today: Date

    init(entries: [CalendarEntry], isLoading: Bool, missingCount: Int = 0, today: Date = ReleaseCalendar.day(of: Date())) {
        self.entries = entries
        self.isLoading = isLoading
        self.missingCount = missingCount
        self.today = today
        var start = today
        #if DEBUG
        // `PLAID_DEBUG_CALENDAR_AT=2014-11-05` opens the calendar on that month, to look at the past.
        if let at = ProcessInfo.processInfo.environment["PLAID_DEBUG_CALENDAR_AT"], let day = ReleaseCalendar.parseDay(at) { start = day }
        #endif
        _scrolledMonth = State(initialValue: ReleaseCalendar.monthStart(of: start))
        _index = State(initialValue: ReleaseCalendar.Index(entries: entries, today: today))
    }

    private var month: Date { scrolledMonth ?? ReleaseCalendar.monthStart(of: today) }
    /// Rows of the month on screen: its cells end on its last day, not on a full week.
    private var weekCount: Int { (ReleaseCalendar.monthCells(containing: month).count + 6) / 7 }

    private var months: [Date] { index.months }
    /// The days of the shown month with a release, in order.
    private var days: [Date] { index.days(in: month) }
    private var isOnThisMonth: Bool { Calendar.utc.isDate(month, equalTo: today, toGranularity: .month) }
    private var nextRelease: Date? { index.nextRelease(from: today) }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                VStack(spacing: 0) {
                    header
                    WeekdayLetters()
                    // The months are pages of a scroll view, as in Apple's Calendar: the month follows the finger, keeps
                    // its momentum and springs back at the ends. The arrows turn the same pages.
                    ScrollView(.horizontal) {
                        LazyHStack(alignment: .top, spacing: 0) {
                            ForEach(months, id: \.self) { page in
                                MonthGrid(month: page, today: today, selected: selected, releaseDays: index.releaseDays) { day in
                                    selected = day
                                    withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo(day, anchor: .top) }
                                }
                                .equatable()
                                .containerRelativeFrame(.horizontal)
                            }
                        }
                        .scrollTargetLayout()
                    }
                    .scrollTargetBehavior(.paging)
                    .scrollPosition(id: $scrolledMonth)
                    .scrollIndicators(.hidden)
                    // As tall as the month on screen has weeks: the list below moves up under a short month.
                    .frame(height: CGFloat(weekCount) * DayMark.height)
                    .animation(reduceMotion ? nil : .snappy(duration: 0.3), value: weekCount)
                    Divider().overlay(Theme.Palette.surfaceRaised).padding(.top, Theme.Spacing.xs)
                    agenda
                }
                // The list opens on what comes next, the releases already out above it.
                .onChange(of: entries) { index = ReleaseCalendar.Index(entries: entries, today: today) }
                .onChange(of: month, initial: true) {
                    selected = nil
                    let opening = ReleaseCalendar.openingDay(of: month, among: days, today: today)
                    if days.contains(opening) { proxy.scrollTo(opening, anchor: .top) }
                }
            }
            .background(Theme.Palette.canvas)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if !isOnThisMonth {
                        Button("Aujourd'hui") { show(ReleaseCalendar.monthStart(of: today)) }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("OK") { dismiss() }.fontWeight(.semibold)
                }
            }
            .toolbarBackground(.hidden, for: .navigationBar)
            .sensoryFeedback(.selection, trigger: selected)
            .sensoryFeedback(.selection, trigger: month)
        }
        .presentationDragIndicator(.visible)
    }

    // MARK: Month

    /// « Décembre 2026 » and the arrows. The name changes at once, as in Apple's Calendar: no transition.
    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.xs) {
            VStack(alignment: .leading, spacing: 2) {
                (Text(Self.monthName(month)).fontWeight(.bold)
                    + Text(" " + Self.year(month)).foregroundStyle(Theme.Palette.textSecondary))
                    .font(.title)
                    .accessibilityAddTraits(.isHeader)
                if isLoading || missingCount > 0 {
                    Text(isLoading ? "Mise à jour…" : "\(missingCount) titre\(missingCount > 1 ? "s" : "") sans date")
                        .font(.caption).foregroundStyle(Theme.Palette.textTertiary)
                }
            }
            Spacer(minLength: Theme.Spacing.s)
            arrow("chevron.left", label: "Mois précédent", step: -1)
            arrow("chevron.right", label: "Mois suivant", step: 1)
        }
        .padding(.horizontal, Theme.Spacing.m)
        .padding(.bottom, Theme.Spacing.xs)
    }

    private func arrow(_ symbol: String, label: String, step: Int) -> some View {
        Button { turn(step) } label: {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .foregroundStyle(Theme.Palette.textPrimary)
        .accessibilityLabel(label)
    }

    private func turn(_ step: Int) {
        show(ReleaseCalendar.month(step, from: month))
    }

    /// Turns the pages to a month, as a swipe would.
    private func show(_ target: Date) {
        guard months.contains(target) else { return }
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.35)) { scrolledMonth = target }
    }

    private static func monthName(_ date: Date) -> String {
        let name = date.formatted(Date.FormatStyle(locale: Locale(identifier: "fr_FR"), timeZone: Calendar.utc.timeZone).month(.wide))
        return name.prefix(1).uppercased() + name.dropFirst()
    }

    private static func year(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(locale: Locale(identifier: "fr_FR"), timeZone: Calendar.utc.timeZone).year())
    }

    // MARK: Agenda

    @ViewBuilder
    private var agenda: some View {
        if days.isEmpty {
            emptyMonth
        } else {
            let watched = library.watchedReleaseIDs()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Theme.Spacing.l) {
                    ForEach(days, id: \.self) { day in
                        DaySection(day: day, entries: index.byDay[day] ?? [], today: today, watched: watched) { entry in
                            dismiss()
                            if case .episode(let season, _, _) = entry.kind {
                                openTitle?(entry.title, season: season)
                            } else {
                                openTitle?(entry.title)
                            }
                        }
                        .id(day)
                    }
                }
                .padding(.horizontal, Theme.Spacing.m)
                .padding(.vertical, Theme.Spacing.m)
            }
            // The list of another month fades in: it is other content, not the same list moved.
            .id(month)
            .transition(.opacity)
            .animation(.easeOut(duration: 0.2), value: month)
            // Room under the last day, so a day chosen in the month can always come up to the top of the list.
            .contentMargins(.bottom, 280, for: .scrollContent)
        }
    }

    /// An empty month is not a dead end: say so, and offer the next release.
    private var emptyMonth: some View {
        VStack(spacing: Theme.Spacing.s) {
            Text(entries.isEmpty ? "Rien à suivre pour l'instant" : "Aucune sortie en \(Self.monthName(month).lowercased())")
                .font(.headline)
            if entries.isEmpty {
                Text("Ajoutez des films et des séries à Ma liste : leurs dates de sortie apparaissent ici.")
                    .font(.subheadline).foregroundStyle(Theme.Palette.textSecondary)
                    .multilineTextAlignment(.center)
            } else if let next = nextRelease, !Calendar.utc.isDate(next, equalTo: month, toGranularity: .month) {
                Button("Prochaine sortie · \(ReleaseCalendar.fullDayWithoutYear(next))") {
                    show(ReleaseCalendar.monthStart(of: next))
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(Theme.Spacing.l)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .id(month)
        .transition(.opacity)
    }
}

// MARK: - The month

/// The month as an index: every day's number, a dot under those with a release. Only those respond to a tap.
private struct MonthGrid: View, Equatable {
    let month: Date
    let today: Date
    let selected: Date?
    let releaseDays: Set<Date>
    let onSelect: (Date) -> Void

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)

    /// A page draws again only when something on it changed: the selection in another month leaves it alone.
    static func == (lhs: MonthGrid, rhs: MonthGrid) -> Bool {
        lhs.month == rhs.month && lhs.today == rhs.today && lhs.selectedHere == rhs.selectedHere
            && lhs.releaseDays == rhs.releaseDays
    }

    private var selectedHere: Date? {
        selected.flatMap { Calendar.utc.isDate($0, equalTo: month, toGranularity: .month) ? $0 : nil }
    }

    var body: some View {
        LazyVGrid(columns: columns, spacing: 0) {
            ForEach(Array(ReleaseCalendar.monthCells(containing: month).enumerated()), id: \.offset) { _, day in
                if let day { cell(day) } else { Color.clear.frame(height: DayMark.height) }
            }
        }
        .padding(.horizontal, Theme.Spacing.xs)
    }

    @ViewBuilder
    private func cell(_ day: Date) -> some View {
        let mark = DayMark(number: Calendar.utc.component(.day, from: day), isToday: day == today, isSelected: day == selected,
                           hasRelease: releaseDays.contains(day))
        if releaseDays.contains(day) {
            Button { onSelect(day) } label: { mark }
                .buttonStyle(.plain)
                .accessibilityLabel("\(ReleaseCalendar.fullDayWithoutYear(day)), sorties")
                .accessibilityAddTraits(day == selected ? .isSelected : [])
        } else {
            mark.accessibilityLabel(ReleaseCalendar.fullDayWithoutYear(day))
        }
    }
}

/// L M M J V S D, fixed above the pages of months.
private struct WeekdayLetters: View {
    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(["L", "M", "M", "J", "V", "S", "D"].enumerated()), id: \.offset) { _, letter in
                Text(letter)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Theme.Palette.textTertiary)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, Theme.Spacing.xs)
        .padding(.bottom, Theme.Spacing.xxs)
        .accessibilityHidden(true)
    }
}

/// One day of the month: its number (today in the accent colour, the selected day in a white disc) and its dot.
private struct DayMark: View {
    static let height: CGFloat = 46

    let number: Int
    let isToday: Bool
    let isSelected: Bool
    let hasRelease: Bool

    var body: some View {
        VStack(spacing: 3) {
            Text("\(number)")
                .font(.body.weight(isToday || isSelected ? .semibold : .regular).monospacedDigit())
                .foregroundStyle(ink)
                .frame(width: 34, height: 34)
                .background(disc, in: Circle())
            Circle()
                .fill(hasRelease && !isSelected ? Theme.Palette.accent : Color.clear)
                .frame(width: 5, height: 5)
        }
        .frame(maxWidth: .infinity, minHeight: Self.height)
        .contentShape(Rectangle())
    }

    private var ink: Color {
        if isSelected { return Color.black }
        if isToday { return Color.white }
        return hasRelease ? Theme.Palette.textPrimary : Theme.Palette.textTertiary
    }

    private var disc: Color {
        if isSelected { return Color.white }
        return isToday ? Theme.Palette.accent : Color.clear
    }
}

// MARK: - A day's releases

private struct DaySection: View {
    let day: Date
    let entries: [CalendarEntry]
    let today: Date
    let watched: Set<String>
    let onOpen: (CalendarEntry) -> Void

    /// « Aujourd'hui », « Demain », « Hier », else « Dimanche 6 décembre »: the year is already in the month's title.
    private var label: String {
        let distance = Calendar.utc.dateComponents([.day], from: today, to: day).day ?? 0
        return abs(distance) <= 1 ? ReleaseCalendar.dayLabel(day, today: today) : ReleaseCalendar.fullDayWithoutYear(day)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Text(label)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(day == today ? Theme.Palette.accent : Theme.Palette.textSecondary)
                .accessibilityAddTraits(.isHeader)
            ForEach(entries) { entry in
                Button { onOpen(entry) } label: { ReleaseRow(entry: entry, isWatched: watched.contains(entry.id)) }
                    .buttonStyle(ReleaseRowStyle())
            }
        }
    }
}

/// One release: its picture, its name, and the episode or « Sortie du film ».
private struct ReleaseRow: View {
    let entry: CalendarEntry
    let isWatched: Bool

    var body: some View {
        HStack(spacing: Theme.Spacing.s) {
            RemoteImage(url: entry.title.backgroundURL ?? entry.title.posterURL, maxPixel: 400,
                        placeholderSymbol: entry.isEpisode ? "tv" : "film")
                .frame(width: 124, height: 70)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                // A hairline in pure white: the picture keeps an edge on the dark canvas, without a tint.
                .overlay { RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.white.opacity(0.1), lineWidth: 1) }
                .overlay { if isWatched { WatchedMark() } }
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.title.name)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.Palette.textPrimary)
                    .lineLimit(2)
                Text(entry.detail)
                    .font(.subheadline)
                    .foregroundStyle(Theme.Palette.textSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Ouvre la fiche")
    }
}

/// A row answers the finger: a slight dip while pressed, back at once.
private struct ReleaseRowStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.8 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}
