import SwiftUI

/// « Calendrier des sorties »: a month of the followed titles' releases and, beside it, what comes out on the focused day.
/// A day with a release shows the title's picture and nothing else (the agenda names it); the page takes the picture of
/// the focused day. Every day takes focus, so the month is explored day by day; a circle of the finger on the clickpad
/// turns the months (ADR 0069).
struct ReleaseCalendarView: View {
    let entries: [CalendarEntry]
    /// The viewer chose a release: the page closes and the film, or the series at that episode, opens.
    let onOpen: (CalendarEntry) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var month: Date
    @State private var today = Date()
    @FocusState private var focusedDay: Date?
    /// The day the agenda shows: the last day focused in the grid, kept while the focus is in the agenda.
    @State private var shownDay: Date?
    @FocusState private var focusedEntry: String?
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
                .frame(width: 600, alignment: .topLeading)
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
        .onChange(of: focusedDay) { _, day in
            if let day { shownDay = day }
        }
    }

    // MARK: Month

    private var header: some View {
        HStack(spacing: Theme.Spacing.s) {
            // Holds the focus while the ring turns: everything else is disabled, so a swipe cannot wander the grid.
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text(ReleaseCalendar.monthTitle(month))
                    .font(Theme.Typography.pageTitle).tracking(Theme.Typography.displayTracking)
                    .foregroundStyle(isSpinning ? Theme.Palette.accent : Theme.Palette.textPrimary)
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
                if let date { dayCell(date) } else { Color.clear.frame(height: DayTile.height) }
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

    @ViewBuilder
    private func dayCell(_ date: Date) -> some View {
        let number = Calendar.utc.component(.day, from: date)
        let isToday = Calendar.utc.isDate(date, inSameDayAs: today)
        if let items = airing[date] {
            Button { open(items) } label: {
                DayTile(number: number, entries: items, isToday: isToday, isPast: date < today)
            }
            // A small lift: the focus engine moves from the scaled frame, and a bigger one covered the next day, which
            // « right » then skipped.
            .buttonStyle(CardFocusStyle(showsRing: true, focusScale: Self.dayFocusScale, maxTiltDegrees: 0))
            .focused($focusedDay, equals: date)
            .accessibilityLabel("\(ReleaseCalendar.dayLabel(date, today: today)), \(items.map { "\($0.title.name) \($0.detail)" }.joined(separator: ", "))")
        } else {
            // Nothing to open, but the day is there to land on: the agenda says it is free and what comes next.
            Button {} label: { EmptyDay(number: number, isToday: isToday) }
                .buttonStyle(EmptyDayStyle())
                .focused($focusedDay, equals: date)
                .accessibilityLabel("\(ReleaseCalendar.fullDayWithoutYear(date)), aucune sortie")
        }
    }

    /// One release opens at once; several are chosen in the agenda.
    private func open(_ items: [CalendarEntry]) {
        if items.count == 1, let only = items.first {
            onOpen(only)
        } else {
            focusedEntry = items.first?.id
        }
    }

    // MARK: Agenda

    @ViewBuilder
    private var agenda: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            if let shownDay, !shown.isEmpty {
                VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                    Text(ReleaseCalendar.dayLabel(shownDay, today: today))
                        .font(Theme.Typography.rowTitle)
                        .contentTransition(.opacity)
                    Text(shown.count == 1 ? "1 sortie" : "\(shown.count) sorties")
                        .font(Theme.Typography.caption).foregroundStyle(Theme.Palette.textSecondary)
                }
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                        ForEach(shown) { entry in
                            Button { onOpen(entry) } label: { AgendaCard(entry: entry) }
                                .buttonStyle(CardFocusStyle(showsRing: true, focusScale: 1.04, maxTiltDegrees: 0))
                                .focused($focusedEntry, equals: entry.id)
                        }
                    }
                    .padding(.vertical, Theme.Spacing.m)
                    .padding(.horizontal, Theme.Spacing.s)
                }
                .scrollClipDisabled()
                .scrollIndicators(.hidden)
                .focusSection()
            } else if let shownDay, !entries.isEmpty {
                freeDay(shownDay)
            } else {
                emptyAgenda
            }
            Spacer(minLength: 0)
        }
        .padding(.top, Theme.Spacing.xl)
        .disabled(isSpinning)
        .animation(reduceMotion ? nil : Theme.Motion.fade, value: shownDay)
    }

    /// A day without a release: say so, and offer the next one after it.
    private func freeDay(_ day: Date) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text(ReleaseCalendar.dayLabel(day, today: today))
                    .font(Theme.Typography.rowTitle)
                    .contentTransition(.opacity)
                Text("Aucune sortie ce jour-là")
                    .font(Theme.Typography.caption).foregroundStyle(Theme.Palette.textSecondary)
            }
            if let next = airing.keys.filter({ $0 > day }).min() {
                Button("Sortie suivante · \(ReleaseCalendar.fullDayWithoutYear(next))") { go(to: next) }
                    .buttonStyle(ChipButtonStyle(isSelected: false))
            }
        }
        .focusSection()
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

/// A day with a release: the title's picture, the day's number over it, and « +N » when more come out that day.
private struct DayTile: View {
    static let height: CGFloat = 112

    let number: Int
    let entries: [CalendarEntry]
    let isToday: Bool
    let isPast: Bool

    var body: some View {
        let first = entries.first
        // The column decides the width: the picture fills it, never the other way round.
        Color.clear
            .frame(maxWidth: .infinity).frame(height: Self.height)
            .background {
                RemoteImage(url: first.flatMap { $0.title.backgroundURL ?? $0.title.posterURL }, maxPixel: 320 * Theme.pixelScale)
                    .saturation(isPast ? 0.2 : 1)
            }
            .overlay { Theme.Gradients.cardScrim.opacity(0.6) }
            .overlay(alignment: .topLeading) {
                // A chip behind the number: readable over any picture, a bright one included.
                Text("\(number)")
                    .font(Theme.Typography.cardTitle.monospacedDigit())
                    .foregroundStyle(isToday ? Color.black : Theme.Palette.textPrimary)
                    .padding(.horizontal, Theme.Spacing.xs)
                    .background(Capsule().fill(isToday ? Color.white : Color.black.opacity(0.55)))
                    .padding(Theme.Spacing.xs)
            }
            .overlay(alignment: .bottomTrailing) {
                if entries.count > 1 {
                    Text("+\(entries.count - 1)")
                        .font(Theme.Typography.badge)
                        .foregroundStyle(Theme.Palette.textPrimary)
                        .padding(.horizontal, Theme.Spacing.xs)
                        .background(Capsule().fill(Theme.Palette.accent))
                        .padding(Theme.Spacing.xs)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.button, style: .continuous))
    }
}

/// A day without a release: its number alone, faint, so the days with pictures are what the eye finds. Focused, it
/// becomes a white tile like every focused control.
private struct EmptyDay: View {
    let number: Int
    let isToday: Bool
    @Environment(\.isFocused) private var isFocused

    var body: some View {
        Text("\(number)")
            .font(Theme.Typography.cardTitle.monospacedDigit())
            .foregroundStyle(isToday || isFocused ? Color.black : Theme.Palette.textTertiary)
            .padding(.horizontal, Theme.Spacing.xs)
            .background { if isToday { Capsule().fill(Color.white) } }
            .padding(Theme.Spacing.xs)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .frame(height: DayTile.height, alignment: .top)
    }
}

private struct EmptyDayStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { EmptyDayBody(configuration: configuration) }
}

private struct EmptyDayBody: View {
    let configuration: ButtonStyleConfiguration
    @Environment(\.isFocused) private var isFocused
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        configuration.label
            .background {
                if isFocused {
                    RoundedRectangle(cornerRadius: Theme.Radius.button, style: .continuous).fill(Color.white)
                }
            }
            .scaleEffect(Theme.Motion.scale(focused: isFocused, pressed: configuration.isPressed,
                                            focusScale: ReleaseCalendarView.dayFocusScale, reduceMotion: reduceMotion))
            .animation(Theme.Motion.focus, value: isFocused)
            .animation(Theme.Motion.press, value: configuration.isPressed)
    }
}

/// One release of the shown day: its picture, name, episode and, when known, a short synopsis.
private struct AgendaCard: View {
    let entry: CalendarEntry

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Spacing.m) {
            RemoteImage(url: entry.title.backgroundURL ?? entry.title.posterURL, maxPixel: 232 * Theme.pixelScale)
                .frame(width: 232, height: 130)
                .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.badge, style: .continuous))
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text(entry.title.name).font(Theme.Typography.cardTitle).lineLimit(2)
                Text(entry.detail).font(Theme.Typography.caption).foregroundStyle(Theme.Palette.textSecondary).lineLimit(2)
                if let synopsis = entry.title.description, !synopsis.isEmpty {
                    Text(synopsis).font(Theme.Typography.caption).foregroundStyle(Theme.Palette.textTertiary).lineLimit(3)
                        .padding(.top, Theme.Spacing.xxs)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(Theme.Spacing.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.Palette.surface.opacity(0.6), in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
