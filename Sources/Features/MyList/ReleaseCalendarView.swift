import SwiftUI

/// « Calendrier des sorties »: a month grid of the followed series' announced episodes and, beside it, what airs on the
/// focused day. Days with an episode are the only ones that take focus, so a few clicks cross the whole month.
struct ReleaseCalendarView: View {
    let entries: [CalendarEntry]
    /// The viewer chose an entry's title: the page closes and the title opens.
    let onOpen: (MediaItem) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var month: Date
    @State private var today = Date()
    @FocusState private var focusedDay: Date?

    init(entries: [CalendarEntry], today: Date = ReleaseCalendar.day(of: Date()), onOpen: @escaping (MediaItem) -> Void) {
        self.entries = entries
        self.onOpen = onOpen
        _today = State(initialValue: today)
        _month = State(initialValue: ReleaseCalendar.monthStart(of: today))
    }

    private var airing: [Date: [CalendarEntry]] { ReleaseCalendar.byDay(entries) }
    private var selected: [CalendarEntry]? { focusedDay.flatMap { airing[$0] } }

    var body: some View {
        // The cover is the safe area (1760 × 960 pt): the month takes the left, the day the right, both its full height.
        HStack(alignment: .top, spacing: Theme.Spacing.xxl) {
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                header
                weekdays
                grid
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            agenda
                .frame(width: 640, alignment: .topLeading)
                .frame(maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.Palette.canvas.ignoresSafeArea())
        .onExitCommand { dismiss() }
        .defaultFocus($focusedDay, firstDayOfMonth)
        .onChange(of: month) { focusedDay = firstDayOfMonth }
    }

    // MARK: Month

    private var header: some View {
        HStack(spacing: Theme.Spacing.m) {
            Text(ReleaseCalendar.monthTitle(month))
                .font(Theme.Typography.pageTitle).tracking(Theme.Typography.displayTracking)
                .contentTransition(.opacity)
            Spacer(minLength: 0)
            monthButton("chevron.left", label: "Mois précédent", step: -1)
            monthButton("chevron.right", label: "Mois suivant", step: 1)
            Button("Aujourd'hui") { month = ReleaseCalendar.monthStart(of: today) }
                .buttonStyle(ChipButtonStyle(isSelected: false))
        }
        .animation(reduceMotion ? nil : Theme.Motion.fade, value: month)
    }

    /// Always live: months with nothing in them are still months, as in Apple's Calendar.
    private func monthButton(_ symbol: String, label: String, step: Int) -> some View {
        Button { month = ReleaseCalendar.month(step, from: month) } label: {
            Image(systemName: symbol).font(.system(size: 26, weight: .semibold)).frame(width: 52, height: 52)
        }
        .buttonStyle(ChipButtonStyle(isSelected: false))
        .accessibilityLabel(label)
    }

    /// Focus lands on the first day with something, else the first day of the month.
    private var firstDayOfMonth: Date? {
        let start = ReleaseCalendar.monthStart(of: month)
        return airing.keys.filter { Calendar.utc.isDate($0, equalTo: start, toGranularity: .month) }.min() ?? nil
    }

    private var weekdays: some View {
        HStack(spacing: 0) {
            ForEach(["L", "M", "M", "J", "V", "S", "D"].enumerated().map { $0 }, id: \.offset) { _, letter in
                Text(letter).font(Theme.Typography.caption).foregroundStyle(Theme.Palette.textTertiary).frame(maxWidth: .infinity)
            }
        }
        .accessibilityHidden(true)
    }

    private var grid: some View {
        let cells = ReleaseCalendar.monthCells(containing: month)
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Theme.Spacing.xs), count: 7), spacing: Theme.Spacing.xs) {
            ForEach(Array(cells.enumerated()), id: \.offset) { _, date in
                if let date { dayCell(date) } else { Color.clear.frame(height: 104) }
            }
        }
        .focusSection()
    }

    @ViewBuilder
    private func dayCell(_ date: Date) -> some View {
        let number = Calendar.utc.component(.day, from: date)
        if let items = airing[date] {
            Button { if let first = items.first { onOpen(first.title) } } label: {
                DayCell(number: number, count: items.count, isToday: Calendar.utc.isDate(date, inSameDayAs: today))
            }
            .buttonStyle(DayCellStyle())
            .focused($focusedDay, equals: date)
            .accessibilityLabel("\(ReleaseCalendar.dayLabel(date, today: today)), \(items.map { "\($0.title.name) \($0.detail)" }.joined(separator: ", "))")
        } else {
            DayCell(number: number, count: 0, isToday: Calendar.utc.isDate(date, inSameDayAs: today))
                .accessibilityHidden(true)
        }
    }

    // MARK: Agenda

    private var agenda: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            Text("Calendrier des sorties")
                .font(Theme.Typography.caption.weight(.semibold)).textCase(.uppercase).tracking(2)
                .foregroundStyle(Theme.Palette.textTertiary)
            if let selected, let focusedDay {
                Text(ReleaseCalendar.dayLabel(focusedDay, today: today))
                    .font(Theme.Typography.rowTitle)
                ForEach(selected) { entry in
                    AgendaEntry(entry: entry)
                }
            } else {
                Text("Rien ne sort ce mois-ci.").font(Theme.Typography.body).foregroundStyle(Theme.Palette.textSecondary)
            }
            Spacer(minLength: 0)
        }
        .animation(reduceMotion ? nil : Theme.Motion.fade, value: focusedDay)
    }
}

private struct DayCell: View {
    let number: Int
    let count: Int
    let isToday: Bool
    @Environment(\.isFocused) private var isFocused

    var body: some View {
        VStack(spacing: Theme.Spacing.xxs) {
            Text("\(number)")
                .font(Theme.Typography.cardTitle.monospacedDigit())
                // Black on the white focused tile: the tile's own colour, not the system scheme, decides.
                .foregroundStyle(isFocused ? Color.black : (count > 0 ? Theme.Palette.textPrimary : Theme.Palette.textTertiary))
            Circle().fill(count > 0 ? Theme.Palette.accent : Color.clear).frame(width: 10, height: 10)
        }
        .frame(maxWidth: .infinity, minHeight: 104)
        .overlay {
            if isToday { RoundedRectangle(cornerRadius: Theme.Radius.button, style: .continuous).strokeBorder(Theme.Palette.textTertiary, lineWidth: 2) }
        }
    }
}

private struct DayCellStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { DayCellBody(configuration: configuration) }
}

private struct DayCellBody: View {
    let configuration: ButtonStyleConfiguration
    @Environment(\.isFocused) private var isFocused
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        configuration.label
            .background(isFocused ? Color.white : Theme.Palette.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.button, style: .continuous))
            .scaleEffect(Theme.Motion.scale(focused: isFocused, pressed: configuration.isPressed, focusScale: 1.06, reduceMotion: reduceMotion))
            .animation(Theme.Motion.focus, value: isFocused)
            .animation(Theme.Motion.press, value: configuration.isPressed)
    }
}

private struct AgendaEntry: View {
    let entry: CalendarEntry

    var body: some View {
        HStack(spacing: Theme.Spacing.m) {
            RemoteImage(url: entry.title.posterURL, maxPixel: 300)
                .frame(width: 88, height: 132)
                .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.badge, style: .continuous))
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text(entry.title.name).font(Theme.Typography.cardTitle).lineLimit(2)
                Text(entry.detail).font(Theme.Typography.caption).foregroundStyle(Theme.Palette.textSecondary).lineLimit(2)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
