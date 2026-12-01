import SwiftUI

/// The calendar button at the trailing end of the « Prochains épisodes » title: thin Liquid Glass from iOS 26.
struct MobileCalendarButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Theme.Spacing.xxs) {
                Image(systemName: "calendar")
                Image(systemName: "arrow.right")
            }
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, Theme.Spacing.s)
            .frame(minHeight: 44)
            .contentShape(Capsule())
        }
        .modifier(ThinGlass())
        .foregroundStyle(Theme.Palette.textPrimary)
        .accessibilityLabel("Calendrier des sorties")
        .accessibilityHint("Ouvre les épisodes à venir par date")
    }
}

private struct ThinGlass: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular.interactive(), in: Capsule())
        } else {
            content.background(Theme.Palette.surfaceRaised, in: Capsule())
        }
    }
}

/// A month at a time: the grid marks the days that have an episode, the list under it says which, day by day.
struct MobileUpcomingCalendar: View {
    let episodes: [UpcomingEpisode]
    @Environment(\.dismiss) private var dismiss
    @State private var month = Date()
    @State private var selected: Date?
    private let today = Date()

    private var days: [UpcomingEpisode.Day] { UpcomingEpisode.days(episodes) }
    private var airing: [Date: [UpcomingEpisode]] { Dictionary(uniqueKeysWithValues: days.map { ($0.date, $0.episodes) }) }
    private var monthStart: Date { Calendar.utc.dateInterval(of: .month, for: month)?.start ?? month }
    private var monthDays: [UpcomingEpisode.Day] { days.filter { Calendar.utc.isDate($0.date, equalTo: monthStart, toGranularity: .month) } }
    private var months: [Date] { Set(days.compactMap { Calendar.utc.dateInterval(of: .month, for: $0.date)?.start }).sorted() }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                    monthHeader
                    grid
                    ForEach(selected.flatMap { day in monthDays.filter { $0.date == day } } ?? monthDays) { day in
                        section(day)
                    }
                    if monthDays.isEmpty {
                        Text("Aucun épisode annoncé ce mois-ci.").foregroundStyle(Theme.Palette.textSecondary)
                    }
                }
                .padding(Theme.Spacing.m)
            }
            .navigationTitle("Calendrier des sorties")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("OK") { dismiss() } } }
            .onAppear {
                if let first = days.first(where: { $0.date >= Calendar.utc.startOfDay(for: today) }) { month = first.date }
            }
        }
        .presentationDetents([.large])
    }

    private var monthHeader: some View {
        HStack {
            Text(UpcomingEpisode.monthTitle(month)).font(.title2.weight(.bold))
            Spacer()
            step("chevron.left", label: "Mois précédent", target: months.last { $0 < monthStart })
            step("chevron.right", label: "Mois suivant", target: months.first { $0 > monthStart })
        }
    }

    private func step(_ symbol: String, label: String, target: Date?) -> some View {
        Button { month = target ?? month; selected = nil } label: {
            Image(systemName: symbol).frame(width: 44, height: 44)
        }
        .disabled(target == nil)
        .accessibilityLabel(label)
    }

    private var grid: some View {
        VStack(spacing: Theme.Spacing.xxs) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 7)) {
                ForEach(Array(["L", "M", "M", "J", "V", "S", "D"].enumerated()), id: \.offset) { _, letter in
                    Text(letter).font(.caption).foregroundStyle(Theme.Palette.textTertiary)
                }
            }
            .accessibilityHidden(true)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 4) {
                ForEach(Array(UpcomingEpisode.monthCells(containing: month).enumerated()), id: \.offset) { _, date in
                    if let date { cell(date) } else { Color.clear.frame(height: 44) }
                }
            }
        }
    }

    @ViewBuilder
    private func cell(_ date: Date) -> some View {
        let number = Calendar.utc.component(.day, from: date)
        let count = airing[date]?.count ?? 0
        let isSelected = selected == date
        let label = VStack(spacing: 2) {
            Text("\(number)").font(.callout.monospacedDigit())
            Circle().fill(count > 0 ? Theme.Palette.accent : Color.clear).frame(width: 6, height: 6)
        }
        .frame(maxWidth: .infinity, minHeight: 48)
        .foregroundStyle(isSelected ? Color.black : (count > 0 ? Theme.Palette.textPrimary : Theme.Palette.textTertiary))
        .background(isSelected ? Color.white : (count > 0 ? Theme.Palette.surface : Color.clear), in: RoundedRectangle(cornerRadius: Theme.Radius.badge))
        if count > 0 {
            Button { selected = isSelected ? nil : date } label: { label }
                .buttonStyle(.plain)
                .accessibilityLabel("\(UpcomingEpisode.dayLabel(date, today: today)), \(count) épisode\(count > 1 ? "s" : "")")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
        } else {
            label.accessibilityHidden(true)
        }
    }

    private func section(_ day: UpcomingEpisode.Day) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text(UpcomingEpisode.dayLabel(day.date, today: today)).font(.headline)
            ForEach(day.episodes) { episode in
                PosterLink(item: episode.series, context: "calendar-\(episode.id)") {
                    HStack(spacing: Theme.Spacing.s) {
                        RemoteImage(url: episode.series.posterURL, maxPixel: 200, placeholderSymbol: "tv")
                            .frame(width: 44, height: 66)
                            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.badge))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(episode.series.name).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.Palette.textPrimary)
                            Text([episode.code, episode.displayName].compactMap { $0 }.joined(separator: " · "))
                                .font(.caption).foregroundStyle(Theme.Palette.textSecondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: 66)
                }
            }
        }
        .accessibilityElement(children: .contain)
    }
}
