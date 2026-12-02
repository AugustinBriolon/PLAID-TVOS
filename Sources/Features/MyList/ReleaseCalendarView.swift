import SwiftUI

/// « Calendrier des sorties », as on the iPhone (ADR 0073): the month is the index (every day's number, a dot under
/// those with a release), the month's releases are the list beside it, each with its picture and one click from its
/// page. Focusing a day brings its releases to the top of the list; clicking it steps into them. Every day takes focus,
/// so the month is explored day by day; a circle of the finger on the clickpad turns the months (ADR 0069).
struct ReleaseCalendarView: View {
    let entries: [CalendarEntry]
    /// The viewer chose a release: the page closes and the film, or the series at that episode, opens.
    let onOpen: (CalendarEntry) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(LibraryStore.self) private var library
    @State private var month: Date
    @State private var today = Date()
    @FocusState private var focusedDay: Date?
    /// The day the agenda shows: the last day focused in the grid, kept while the focus is in the agenda.
    @State private var shownDay: Date?
    @FocusState private var focusedEntry: String?
    /// The day of the release last focused in the list: « left » from the list goes back to it, not to whichever day
    /// happens to face the release on screen.
    @State private var listDay: Date?
    @State private var ring: RemoteRingInput?
    @State private var stepper = RingStepper()
    /// The ring is turning: the month changes under the viewer's finger, the days and buttons wait for it to stop.
    @State private var isSpinning = false
    @State private var spinEnd: Task<Void, Never>?
    @FocusState private var titleFocused: Bool
    @AppStorage(StorageKey.calendarRingHints) private var ringHints = 0
    @State private var showsRingHint = false
    /// The releases grouped by day, rebuilt only when they change: every focus move redraws the month, and grouping
    /// them again for each of its days cost far more than a frame (ADR 0073).
    @State private var index: ReleaseCalendar.Index

    init(entries: [CalendarEntry], today: Date = ReleaseCalendar.day(of: Date()), onOpen: @escaping (CalendarEntry) -> Void) {
        self.entries = entries
        self.onOpen = onOpen
        _today = State(initialValue: today)
        _month = State(initialValue: ReleaseCalendar.monthStart(of: today))
        _index = State(initialValue: ReleaseCalendar.Index(entries: entries, today: today))
    }

    /// Lifts a focused day without covering the gap to its neighbours.
    static let dayFocusScale: CGFloat = 1.04

    private var airing: [Date: [CalendarEntry]] { index.byDay }
    private var shown: [CalendarEntry] { shownDay.flatMap { airing[$0] } ?? [] }
    /// The days of the shown month with a release, in order: the sections of the list.
    private var days: [Date] { index.days(in: month) }
    private var nextRelease: Date? { index.nextRelease(from: today) }
    private var isOnThisMonth: Bool { Calendar.utc.isDate(month, equalTo: today, toGranularity: .month) }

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
                .frame(width: 680, alignment: .topLeading)
                .frame(maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            BakedBackdrop(url: shown.first.flatMap { $0.title.backgroundURL ?? $0.title.posterURL }, dimming: 0.86)
                .ignoresSafeArea()
        }
        .onExitCommand { dismiss() }
        .defaultFocus($focusedDay, firstDayOfMonth)
        .onAppear {
            shownDay = firstDayOfMonth
            ring = RemoteRingInput { spin($0) }
            showsRingHint = ringHints < 3 && RemoteRingInput.isAvailable
            ringHints += 1
        }
        .onDisappear {
            ring?.stop()
            ring = nil
            // The ring took the clickpad's only touch callback: give it back to the cards' tilt.
            RemoteTiltModel.shared.start()
        }
        .onChange(of: entries) { index = ReleaseCalendar.Index(entries: entries, today: today) }
        .onChange(of: month) {
            shownDay = firstDayOfMonth
            if !isSpinning { focusedDay = firstDayOfMonth }
        }
        .onChange(of: focusedEntry) { old, entry in
            guard let entry else { return }
            let day = index.byDay.first { $0.value.contains { $0.id == entry } }?.key
            // Entering the list from the month: on the focused day's releases, else on the next ones, whichever
            // release happens to face that day on screen.
            if old == nil, let from = shownDay, day != from,
               let target = days.first(where: { $0 >= from }).flatMap({ airing[$0]?.first }), target.id != entry {
                focusedEntry = target.id
                return
            }
            listDay = day
        }
        .onChange(of: focusedDay) { old, day in
            guard let day else { return }
            // Coming back from the list: to the day of the release that was focused.
            if old == nil, let back = listDay, back != day, Calendar.utc.isDate(back, equalTo: month, toGranularity: .month) {
                listDay = nil
                focusedDay = back
                return
            }
            listDay = nil
            shownDay = day
        }
    }

    // MARK: Month

    private var header: some View {
        HStack(spacing: Theme.Spacing.s) {
            // Holds the focus while the ring turns: everything else is disabled, so a swipe cannot wander the grid.
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                (Text(ReleaseCalendar.monthName(month))
                    + Text(" " + ReleaseCalendar.year(month)).foregroundStyle(isSpinning ? Theme.Palette.accent : Theme.Palette.textSecondary))
                    .font(Theme.Typography.pageTitle).tracking(Theme.Typography.displayTracking)
                    .foregroundStyle(isSpinning ? Theme.Palette.accent : Theme.Palette.textPrimary)
                    .accessibilityLabel(ReleaseCalendar.monthTitle(month))
                    .focusable(isSpinning)
                    .focused($titleFocused)
                if showsRingHint {
                    // Readable from the couch, and next to what it changes.
                    Label("Faites un cercle sur le pavé pour changer de mois", systemImage: "arrow.trianglehead.2.clockwise.rotate.90")
                        .font(Theme.Typography.body)
                        .foregroundStyle(Theme.Palette.textSecondary)
                }
            }
            Spacer(minLength: 0)
            Group {
                if !isOnThisMonth {
                    Button { month = ReleaseCalendar.monthStart(of: today) } label: { Text("Aujourd'hui").headerControl() }
                        .buttonStyle(HeaderControlStyle())
                }
                monthButton("chevron.left", label: "Mois précédent", step: -1)
                monthButton("chevron.right", label: "Mois suivant", step: 1)
            }
            .disabled(isSpinning)
        }
        // Full width: « up » from any day of the first week reaches the buttons at the far right.
        // No transition on the month's name: it changes at once, as in Apple's Calendar.
        .focusSection()
    }

    /// Always live: months with nothing in them are still months, as in Apple's Calendar.
    private func monthButton(_ symbol: String, label: String, step: Int) -> some View {
        Button { month = ReleaseCalendar.month(step, from: month) } label: {
            Image(systemName: symbol).headerControl(square: true)
        }
        .buttonStyle(HeaderControlStyle())
        .accessibilityLabel(label)
    }

    /// Focus lands on the next release of the month, else its first one, else today or the 1st.
    private var firstDayOfMonth: Date {
        ReleaseCalendar.openingDay(of: month, among: Array(airing.keys), today: today)
    }

    private var weekdays: some View {
        HStack(spacing: Theme.Spacing.xs) {
            ForEach(["Lun", "Mar", "Mer", "Jeu", "Ven", "Sam", "Dim"], id: \.self) { name in
                Text(name.uppercased())
                    .font(Theme.Typography.caption.weight(.semibold)).tracking(1.5)
                    .foregroundStyle(Theme.Palette.textTertiary)
                    .frame(maxWidth: .infinity)
            }
        }
        .accessibilityHidden(true)
    }

    private var grid: some View {
        let cells = ReleaseCalendar.monthCells(containing: month)
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Theme.Spacing.xs), count: 7), spacing: Theme.Spacing.xs) {
            ForEach(Array(cells.enumerated()), id: \.offset) { _, date in
                if let date { dayCell(date) } else { Color.clear.frame(height: DayMark.height) }
            }
        }
        .focusSection()
        .disabled(isSpinning)
    }

    /// One circle step: the next or previous month. The first step parks the focus on the month's name; half a second
    /// after the last one, the focus comes back to the month's opening day.
    private func spin(_ radians: Double) {
        let steps = stepper.add(radians)
        guard steps != 0 else { return }
        // Found it: the hint has done its job.
        showsRingHint = false
        ringHints = 3
        if !isSpinning {
            isSpinning = true
            titleFocused = true
        }
        month = ReleaseCalendar.month(steps, from: month)
        spinEnd?.cancel()
        spinEnd = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            isSpinning = false
            await Task.yield()
            focusedDay = firstDayOfMonth
        }
    }

    private func dayCell(_ date: Date) -> some View {
        let items = airing[date]
        // Clicking a day steps into its releases; a free day is there to land on, with nothing to open.
        return Button { focusedEntry = items?.first?.id } label: {
            DayMark(number: Calendar.utc.component(.day, from: date), isToday: date == today, hasRelease: items != nil)
        }
        .buttonStyle(DayMarkStyle())
        .focused($focusedDay, equals: date)
        .accessibilityLabel(items.map { "\(ReleaseCalendar.dayLabel(date, today: today)), \($0.map { "\($0.title.name) \($0.detail)" }.joined(separator: ", "))" }
            ?? "\(ReleaseCalendar.fullDayWithoutYear(date)), aucune sortie")
    }

    // MARK: Agenda

    @ViewBuilder
    private var agenda: some View {
        if days.isEmpty {
            emptyAgenda
                .padding(.top, Theme.Spacing.xl)
                .disabled(isSpinning)
        } else {
            let watched = library.watchedReleaseIDs()
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    LazyVStack(alignment: .leading, spacing: Theme.Spacing.l) {
                        ForEach(days, id: \.self) { day in
                            DaySection(day: day, entries: airing[day] ?? [], today: today, watched: watched,
                                       focusedEntry: $focusedEntry, onOpen: onOpen)
                                .id(day)
                        }
                    }
                    .padding(.vertical, Theme.Spacing.m)
                    .padding(.horizontal, Theme.Spacing.s)
                }
                .scrollIndicators(.hidden)
                // The day scrolled past stops at the list's own edge, level with the month's title.
                .clipped()
                .padding(.top, Theme.Spacing.m)
                // The focused day's releases come to the top of the list: the month is its index.
                .onChange(of: shownDay, initial: true) { _, day in
                    guard let day, airing[day] != nil else { return }
                    withAnimation(reduceMotion ? nil : Theme.Motion.fade) { proxy.scrollTo(day, anchor: .top) }
                }
            }
            .focusSection()
            .disabled(isSpinning)
        }
    }

    /// Focus on a day, turning the month first when it is in another one.
    private func go(to day: Date) {
        if Calendar.utc.isDate(day, equalTo: month, toGranularity: .month) {
            focusedDay = day
        } else {
            month = ReleaseCalendar.monthStart(of: day)
        }
    }

    /// An empty month is not a dead end: say why, and offer the next release.
    private var emptyAgenda: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            Text(entries.isEmpty ? "Rien à suivre pour l'instant" : "Aucune sortie ce mois-ci")
                .font(Theme.Typography.rowTitle)
            Text(entries.isEmpty
                 ? "Ajoutez des films et des séries à Ma liste : leurs dates de sortie apparaissent ici."
                 : "Les mois suivants ou précédents en contiennent peut-être.")
                .font(Theme.Typography.body).foregroundStyle(Theme.Palette.textSecondary)
            if let next = nextRelease, !Calendar.utc.isDate(next, equalTo: month, toGranularity: .month) {
                Button("Prochaine sortie · \(ReleaseCalendar.fullDayWithoutYear(next))") { go(to: next) }
                .buttonStyle(ChipButtonStyle(isSelected: false))
            }
        }
        .focusSection()
    }
}

/// One day of the month: its number and, under it, a dot when something comes out. Today wears the accent colour;
/// the focused day a white disc, like every focused control.
private struct DayMark: View {
    static let height: CGFloat = 104

    let number: Int
    let isToday: Bool
    let hasRelease: Bool
    @Environment(\.isFocused) private var isFocused

    var body: some View {
        VStack(spacing: Theme.Spacing.xxs) {
            Text("\(number)")
                .font(Theme.Typography.cardTitle.monospacedDigit())
                .foregroundStyle(ink)
                .frame(width: 68, height: 68)
                .background(disc, in: Circle())
            Circle()
                .fill(hasRelease ? Theme.Palette.accent : Color.clear)
                .frame(width: 8, height: 8)
        }
        .frame(maxWidth: .infinity).frame(height: Self.height)
    }

    private var ink: Color {
        if isFocused { return Color.black }
        if isToday { return Color.white }
        return hasRelease ? Theme.Palette.textPrimary : Theme.Palette.textTertiary
    }

    private var disc: Color {
        if isFocused { return Color.white }
        return isToday ? Theme.Palette.accent : Color.clear
    }
}

private struct DayMarkStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { DayMarkBody(configuration: configuration) }
}

private struct DayMarkBody: View {
    let configuration: ButtonStyleConfiguration
    @Environment(\.isFocused) private var isFocused
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        configuration.label
            .scaleEffect(Theme.Motion.scale(focused: isFocused, pressed: configuration.isPressed,
                                            focusScale: ReleaseCalendarView.dayFocusScale, reduceMotion: reduceMotion))
            .animation(Theme.Motion.focus, value: isFocused)
            .animation(Theme.Motion.press, value: configuration.isPressed)
    }
}

/// A day's releases in the list: « Aujourd'hui », « Demain », « Hier », else « Dimanche 6 décembre ».
private struct DaySection: View {
    let day: Date
    let entries: [CalendarEntry]
    let today: Date
    let watched: Set<String>
    var focusedEntry: FocusState<String?>.Binding
    let onOpen: (CalendarEntry) -> Void

    private var label: String {
        let distance = Calendar.utc.dateComponents([.day], from: today, to: day).day ?? 0
        return abs(distance) <= 1 ? ReleaseCalendar.dayLabel(day, today: today) : ReleaseCalendar.fullDayWithoutYear(day)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Text(label)
                .font(Theme.Typography.caption.weight(.semibold))
                .foregroundStyle(day == today ? Theme.Palette.accent : Theme.Palette.textSecondary)
                .accessibilityAddTraits(.isHeader)
            ForEach(entries) { entry in
                Button { onOpen(entry) } label: { AgendaCard(entry: entry, isWatched: watched.contains(entry.id)) }
                    .buttonStyle(CardFocusStyle(showsRing: true, focusScale: 1.04, maxTiltDegrees: 0))
                    .focused(focusedEntry, equals: entry.id)
            }
        }
    }
}

/// One release: its picture (checked when watched, as in a series' episodes), its name and the episode.
private struct AgendaCard: View {
    let entry: CalendarEntry
    let isWatched: Bool

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Spacing.m) {
            RemoteImage(url: entry.title.backgroundURL ?? entry.title.posterURL, maxPixel: 232 * Theme.pixelScale)
                .frame(width: 232, height: 130)
                .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.badge, style: .continuous))
                .overlay(alignment: .topTrailing) { if isWatched { WatchedBadge() } }
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text(entry.title.name).font(Theme.Typography.cardTitle).lineLimit(2)
                Text(entry.detail).font(Theme.Typography.caption).foregroundStyle(Theme.Palette.textSecondary).lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .padding(Theme.Spacing.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.Palette.surface.opacity(0.6), in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
