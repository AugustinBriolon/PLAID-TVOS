import SwiftUI

/// « Calendrier des sorties »: a month grid of the followed series' announced episodes and, beside it, what airs on the
/// focused day. Days with an episode are the only ones that take focus, so a few clicks cross the whole month.
struct UpcomingCalendarView: View {
    let episodes: [UpcomingEpisode]
    /// The viewer chose an episode's series: the page closes and the title opens.
    let onOpen: (MediaItem) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var month: Date
    @State private var today = Date()
    @FocusState private var focusedDay: Date?

    init(episodes: [UpcomingEpisode], today: Date = Date(), onOpen: @escaping (MediaItem) -> Void) {
        self.episodes = episodes
        self.onOpen = onOpen
        _today = State(initialValue: today)
        _month = State(initialValue: UpcomingEpisode.days(episodes).first(where: { $0.date >= Calendar.utc.startOfDay(for: today) })?.date ?? today)
    }

    private var days: [UpcomingEpisode.Day] { UpcomingEpisode.days(episodes) }
    private var airing: [Date: [UpcomingEpisode]] { Dictionary(uniqueKeysWithValues: days.map { ($0.date, $0.episodes) }) }
    private var months: [Date] {
        let starts = Set(days.compactMap { Calendar.utc.dateInterval(of: .month, for: $0.date)?.start })
        return starts.sorted()
    }
    private var selected: UpcomingEpisode.Day? { days.first { $0.date == focusedDay } }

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
            Text(UpcomingEpisode.monthTitle(month))
                .font(Theme.Typography.pageTitle).tracking(Theme.Typography.displayTracking)
                .contentTransition(.opacity)
            Spacer(minLength: 0)
            monthButton("chevron.left", label: "Mois précédent", target: previousMonth)
            monthButton("chevron.right", label: "Mois suivant", target: nextMonth)
        }
        .animation(reduceMotion ? nil : Theme.Motion.fade, value: month)
    }

    private func monthButton(_ symbol: String, label: String, target: Date?) -> some View {
        Button { if let target { month = target } } label: {
            Image(systemName: symbol).font(.system(size: 26, weight: .semibold)).frame(width: 52, height: 52)
        }
        .buttonStyle(ChipButtonStyle(isSelected: false))
        .disabled(target == nil)
        .accessibilityLabel(label)
    }

    private var previousMonth: Date? { months.last { $0 < monthStart } }
    private var nextMonth: Date? { months.first { $0 > monthStart } }
    private var monthStart: Date { Calendar.utc.dateInterval(of: .month, for: month)?.start ?? month }
    private var firstDayOfMonth: Date? { days.first { $0.date >= monthStart && Calendar.utc.isDate($0.date, equalTo: monthStart, toGranularity: .month) }?.date }

    private var weekdays: some View {
        HStack(spacing: 0) {
            ForEach(["L", "M", "M", "J", "V", "S", "D"].enumerated().map { $0 }, id: \.offset) { _, letter in
                Text(letter).font(Theme.Typography.caption).foregroundStyle(Theme.Palette.textTertiary).frame(maxWidth: .infinity)
            }
        }
        .accessibilityHidden(true)
    }

    private var grid: some View {
        let cells = UpcomingEpisode.monthCells(containing: month)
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
            Button { if let first = items.first { onOpen(first.series) } } label: {
                DayCell(number: number, count: items.count, isToday: Calendar.utc.isDate(date, inSameDayAs: today))
            }
            .buttonStyle(DayCellStyle())
            .focused($focusedDay, equals: date)
            .accessibilityLabel("\(UpcomingEpisode.dayLabel(date, today: today)), \(items.count) épisode\(items.count > 1 ? "s" : "")")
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
            if let selected {
                Text(UpcomingEpisode.dayLabel(selected.date, today: today))
                    .font(Theme.Typography.rowTitle)
                ForEach(selected.episodes) { episode in
                    AgendaEpisode(episode: episode)
                }
            } else {
                Text("Aucun épisode annoncé ce mois-ci.").font(Theme.Typography.body).foregroundStyle(Theme.Palette.textSecondary)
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

private struct AgendaEpisode: View {
    let episode: UpcomingEpisode

    var body: some View {
        HStack(spacing: Theme.Spacing.m) {
            RemoteImage(url: episode.series.posterURL, maxPixel: 300)
                .frame(width: 88, height: 132)
                .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.badge, style: .continuous))
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text(episode.series.name).font(Theme.Typography.cardTitle).lineLimit(2)
                Text([episode.code, episode.displayName].compactMap { $0 }.joined(separator: " · "))
                    .font(Theme.Typography.caption).foregroundStyle(Theme.Palette.textSecondary).lineLimit(2)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
