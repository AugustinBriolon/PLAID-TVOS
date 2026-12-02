import SwiftUI

/// « Calendrier des sorties », laid out like Apple's Calendar month view: weeks scroll without end, the month in the
/// title follows the scroll, and each day lists what comes out. It covers every film and series of Ma liste, past and
/// to come.
struct MobileReleaseCalendar: View {
    let entries: [CalendarEntry]
    let isLoading: Bool
    let missingCount: Int

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openTitle) private var openTitle
    /// The week at the top of the list. Written to scroll, read to title the month: one source of truth, so the first
    /// value (today's week) is where the list opens, with no scroll to a row that is not laid out yet.
    @State private var scrolledWeek: Date?
    @State private var topWeek: Date
    /// The day tapped: its releases show as cards under the weeks, the month stays in view.
    @State private var selected: Date?
    private let today: Date

    init(entries: [CalendarEntry], isLoading: Bool, missingCount: Int = 0, today: Date = ReleaseCalendar.day(of: Date())) {
        self.entries = entries
        self.isLoading = isLoading
        self.missingCount = missingCount
        self.today = today
        var start = ReleaseCalendar.weekStart(of: today)
        #if DEBUG
        // `PLAID_DEBUG_CALENDAR_AT=2014-11-05` opens the calendar on that day, to look at the past without a swipe tool.
        if let at = ProcessInfo.processInfo.environment["PLAID_DEBUG_CALENDAR_AT"], let day = ReleaseCalendar.parseDay(at) {
            start = ReleaseCalendar.weekStart(of: day)
        }
        #endif
        _topWeek = State(initialValue: start)
        _scrolledWeek = State(initialValue: start)
    }

    private var byDay: [Date: [CalendarEntry]] { ReleaseCalendar.byDay(entries) }
    private var range: ClosedRange<Date> {
        ReleaseCalendar.monthRange(earliest: entries.map(\.date).min(), latest: entries.map(\.date).max(), today: today)
    }
    private var weeks: [Date] { ReleaseCalendar.weeks(in: range) }
    private var shownMonth: Date { ReleaseCalendar.titleMonth(topWeek: topWeek) }
    /// Today's week is among the weeks on screen: a phone shows about eight.
    private var isOnToday: Bool {
        let offset = ReleaseCalendar.weekStart(of: today).timeIntervalSince(topWeek) / (7 * 86_400)
        return (0..<7).contains(offset.rounded())
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                weekdayHeader
                Divider().overlay(Theme.Palette.surfaceRaised)
                weekList
            }
            .background(Theme.Palette.canvas)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
            .sensoryFeedback(.selection, trigger: selected)
        }
        .presentationDragIndicator(.visible)
    }

    // MARK: Chrome

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            VStack(spacing: 0) {
                Text(ReleaseCalendar.monthTitle(shownMonth))
                    .font(.headline)
                    .contentTransition(.numericText())
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: shownMonth)
                if isLoading || missingCount > 0 {
                    Text(isLoading ? "Mise à jour…" : "\(missingCount) titre\(missingCount > 1 ? "s" : "") sans date")
                        .font(.caption2).foregroundStyle(Theme.Palette.textTertiary)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
        }
        // Both arrows are always live: a month is a week-scroll away, never a wall (the range reaches decades each way).
        ToolbarItem(placement: .topBarLeading) { arrow("chevron.left", label: "Mois précédent", step: -1) }
        ToolbarItem(placement: .topBarTrailing) {
            HStack(spacing: 0) {
                arrow("chevron.right", label: "Mois suivant", step: 1)
                Button("OK") { dismiss() }.fontWeight(.semibold)
            }
        }
    }

    private func arrow(_ symbol: String, label: String, step: Int) -> some View {
        Button {
            scroll(to: ReleaseCalendar.arrowTarget(from: topWeek, step: step, in: range))
        } label: {
            Image(systemName: symbol).frame(width: 44, height: 44)
        }
        .accessibilityLabel(label)
    }

    private var weekdayHeader: some View {
        HStack(spacing: 0) {
            ForEach(Array(["L", "M", "M", "J", "V", "S", "D"].enumerated()), id: \.offset) { _, letter in
                Text(letter).font(.caption.weight(.medium)).foregroundStyle(Theme.Palette.textTertiary).frame(maxWidth: .infinity)
            }
        }
        .padding(.vertical, Theme.Spacing.xs)
        .accessibilityHidden(true)
    }

    /// The selected day's cards, with « Aujourd'hui » above them, bottom right, in glass.
    private var bottomBar: some View {
        VStack(alignment: .trailing, spacing: 0) {
            todayButton
            if let day = selected, let items = byDay[day], !items.isEmpty {
                DayCards(day: day, entries: items) { item in
                    dismiss()
                    openTitle?(item)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .animation(reduceMotion ? nil : .smooth(duration: 0.28), value: selected)
    }

    /// Back to this week from wherever the scroll went.
    @ViewBuilder
    private var todayButton: some View {
        Button { scroll(to: ReleaseCalendar.weekStart(of: today)) } label: {
            Text("Aujourd'hui").font(.subheadline.weight(.semibold)).padding(.horizontal, Theme.Spacing.m).frame(minHeight: 44)
        }
        .modifier(CalendarGlass())
        .foregroundStyle(Theme.Palette.textPrimary)
        .padding(.trailing, Theme.Spacing.m)
        .padding(.bottom, Theme.Spacing.s)
        .opacity(isOnToday ? 0.55 : 1)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: isOnToday)
        .accessibilityHint("Revient à la semaine en cours")
    }

    // MARK: Weeks

    private var weekList: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(weeks, id: \.self) { week in
                    WeekRow(week: week, today: today, byDay: byDay, selected: selected) { day in
                        // Tapping the selected day again puts the cards away.
                        selected = selected == day ? nil : day
                    }
                    .id(week)
                }
            }
            .scrollTargetLayout()
        }
        .contentMargins(.bottom, Theme.Spacing.s, for: .scrollContent)
        .scrollPosition(id: $scrolledWeek, anchor: .top)
        .scrollTargetBehavior(.viewAligned)
        .onChange(of: scrolledWeek) { _, week in if let week { topWeek = week } }
    }

    private func scroll(to week: Date) {
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.35)) { scrolledWeek = week }
    }
}

extension Date: @retroactive Identifiable { public var id: Date { self } }

struct CalendarGlass: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular.interactive(), in: Capsule())
        } else {
            content.background(Theme.Palette.surfaceRaised, in: Capsule())
        }
    }
}

// MARK: - A week

private struct WeekRow: View {
    let week: Date
    let today: Date
    let byDay: [Date: [CalendarEntry]]
    let selected: Date?
    let onSelect: (Date) -> Void

    private var days: [Date] { (0..<7).map { ReleaseCalendar.addingDays($0, to: week) } }

    var body: some View {
        VStack(spacing: 0) {
            // The month's name over its first day, as Apple's Calendar does, so the eye follows the scroll.
            HStack(spacing: 0) {
                ForEach(days, id: \.self) { day in
                    DayCell(day: day, entries: byDay[day] ?? [], isToday: day == today, isSelected: day == selected, showsMonth: Calendar.utc.component(.day, from: day) == 1)
                        .onTapGesture { onSelect(day) }
                }
            }
            Divider().overlay(Theme.Palette.surfaceRaised)
        }
        .accessibilityElement(children: .contain)
    }
}

private struct DayCell: View {
    let day: Date
    let entries: [CalendarEntry]
    let isToday: Bool
    let isSelected: Bool
    let showsMonth: Bool
    /// Rows are as tall as three poster dots and a number: the cell is a target, not a list.
    static let height: CGFloat = 76

    private var number: Int { Calendar.utc.component(.day, from: day) }
    private var isOddMonth: Bool { Calendar.utc.component(.month, from: day) % 2 == 1 }

    var body: some View {
        VStack(spacing: 3) {
            if showsMonth {
                Text(ReleaseCalendar.shortMonth(day)).font(.caption2.weight(.bold)).foregroundStyle(Theme.Palette.textSecondary)
            }
            Text("\(number)")
                .font(.callout.weight(isToday ? .bold : .regular).monospacedDigit())
                .foregroundStyle(isToday ? Color.white : (entries.isEmpty ? Theme.Palette.textSecondary : Theme.Palette.textPrimary))
                .frame(width: 30, height: 30)
                .background(isToday ? Theme.Palette.accent : (isSelected ? Theme.Palette.surfaceRaised : Color.clear), in: Circle())
            dots
            Spacer(minLength: 0)
        }
        .padding(.top, 6)
        .frame(maxWidth: .infinity, minHeight: Self.height, maxHeight: Self.height)
        .background(isOddMonth ? Theme.Palette.surface.opacity(0.35) : Color.clear)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityAddTraits(entries.isEmpty ? [] : .isButton)
    }

    /// The picture of what comes out that day, so a week reads at a glance without opening a day; « +2 » when
    /// several titles share it.
    @ViewBuilder
    private var dots: some View {
        if let first = entries.first {
            Color.clear
                .frame(height: 30)
                .background {
                    RemoteImage(url: first.title.backgroundURL ?? first.title.posterURL, maxPixel: 160,
                                placeholderSymbol: first.isEpisode ? "tv" : "film")
                }
                .overlay(alignment: .bottomTrailing) {
                    if entries.count > 1 {
                        Text("+\(entries.count - 1)")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 3)
                            .background(Theme.Palette.accent, in: Capsule())
                            .padding(2)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                .padding(.horizontal, 3)
        }
    }

    private var label: String {
        let base = ReleaseCalendar.fullDay(day)
        guard !entries.isEmpty else { return base }
        return base + ", " + entries.map { "\($0.title.name) \($0.detail)" }.joined(separator: ", ")
    }
}

// MARK: - One day

/// The selected day's releases under the weeks: a card per title, side by side, each opening its page.
private struct DayCards: View {
    let day: Date
    let entries: [CalendarEntry]
    let onOpen: (MediaItem) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text(ReleaseCalendar.fullDayWithoutYear(day))
                .font(.footnote.weight(.semibold)).foregroundStyle(Theme.Palette.textSecondary)
                .padding(.horizontal, Theme.Spacing.m)
                .accessibilityAddTraits(.isHeader)
            ScrollView(.horizontal) {
                LazyHStack(spacing: Theme.Spacing.s) {
                    ForEach(entries) { entry in
                        Button { onOpen(entry.title) } label: { DayCard(entry: entry) }
                            .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, Theme.Spacing.m)
            }
            .scrollIndicators(.hidden)
            // A horizontal scroll view takes all the height it is offered: the cards' own.
            .frame(height: DayCard.height)
        }
        .padding(.vertical, Theme.Spacing.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial)
    }
}

private struct DayCard: View {
    static let height: CGFloat = 135

    let entry: CalendarEntry

    var body: some View {
        RemoteImage(url: entry.title.backgroundURL ?? entry.title.posterURL, maxPixel: 720,
                    placeholderSymbol: entry.isEpisode ? "tv" : "film")
            .frame(width: 240, height: Self.height)
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.title.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                    Text(entry.detail).font(.caption).lineLimit(1).opacity(0.8)
                }
                .foregroundStyle(Color.white)
                .padding(Theme.Spacing.s)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.Gradients.cardScrim)
            }
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
            .accessibilityElement(children: .combine)
            .accessibilityHint("Ouvre la fiche")
    }
}
