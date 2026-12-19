import SwiftUI

/// A cast or crew member opened from a given place: the source id lets the page zoom out of that very portrait.
struct PersonRoute: Hashable {
    let member: CastMember
    /// Nil when no portrait on screen stands for the person: the page slides in (`ZoomFromSource`).
    let sourceID: String?
}

/// A portrait and its caption that open the person's page; the page grows out of the round portrait only,
/// like a title page grows out of its poster.
struct PersonLink<Portrait: View, Caption: View>: View {
    let member: CastMember
    let context: String
    /// Side of the round portrait, in points: the zoom source is clipped to a circle of that size.
    let diameter: CGFloat
    @ViewBuilder let portrait: () -> Portrait
    @ViewBuilder let caption: () -> Caption
    @Environment(\.posterNamespace) private var posters

    private var sourceID: String { "person|\(context)|\(member.id)" }

    var body: some View {
        NavigationLink(value: PersonRoute(member: member, sourceID: sourceID)) {
            VStack(spacing: Theme.Spacing.xxs) {
                if let posters {
                    portrait().matchedTransitionSource(id: sourceID, in: posters) { source in
                        // The transition source only takes a rounded rectangle: half the side makes it a circle.
                        source.clipShape(RoundedRectangle(cornerRadius: diameter / 2))
                    }
                } else {
                    portrait()
                }
                caption()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Touch person page over the Apple TV app's `PersonDetailViewModel`: portrait, biography and filmography.
struct MobilePersonView: View {
    @State private var model: PersonDetailViewModel
    @State private var showsBiography = false
    @ScaledMetric(relativeTo: .largeTitle) private var initialSize: CGFloat = 56
    @Environment(\.horizontalSizeClass) private var sizeClass

    init(member: CastMember) {
        _model = State(initialValue: PersonDetailViewModel(member: member))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                header
                if model.state == .loaded {
                    filmography
                        .transition(.opacity)
                }
            }
            .padding(.bottom, Theme.Spacing.xl)
            .frame(maxWidth: sizeClass == .regular ? 1100 : .infinity)
            .frame(maxWidth: .infinity)
        }
        .animation(Theme.Motion.fade, value: model.state)
        .overlay {
            if model.state != .loaded {
                MobileLoadOverlay(state: model.state) { Task { await model.loadIfNeeded() } }
                    .padding(.top, 260)
            }
        }
        .background(Theme.Palette.canvas)
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.loadIfNeeded() }
    }

    // MARK: - Header

    private var header: some View {
        VStack(spacing: Theme.Spacing.s) {
            portrait
                .frame(width: 140, height: 140)
                .padding(.top, Theme.Spacing.m)
            Text(model.name)
                .font(.title.weight(.bold))
                .foregroundStyle(Theme.Palette.textPrimary)
                .multilineTextAlignment(.center)
            if let birthday = model.birthday {
                Text(birthday)
                    .font(.footnote)
                    .foregroundStyle(Theme.Palette.textTertiary)
            }
            if let biography = model.biography, !biography.isEmpty {
                // Closed by default: the page is the portrait and the films; the text is one tap away.
                DisclosureGroup("Biographie", isExpanded: $showsBiography.animation(Theme.Motion.fade)) {
                    Text(biography)
                        .font(.callout)
                        .foregroundStyle(Theme.Palette.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, Theme.Spacing.xs)
                }
                .font(.callout.weight(.semibold))
                .tint(Theme.Palette.textSecondary)
                .foregroundStyle(Theme.Palette.textPrimary)
                .padding(.top, Theme.Spacing.xs)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, Theme.Spacing.m)
    }

    private var portrait: some View {
        ZStack {
            if let url = model.photoURL {
                RemoteImage(url: url, maxPixel: 140 * Theme.pixelScale, placeholderSymbol: "person.fill")
            } else {
                Theme.Palette.surface
                Text(String(model.name.prefix(1)))
                    .font(.system(size: initialSize, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.Palette.textSecondary)
            }
        }
        .clipShape(Circle())
        .overlay { Circle().strokeBorder(.white.opacity(0.18), lineWidth: 1) }
        .shadow(color: .black.opacity(0.5), radius: 16, y: 8)
        .accessibilityHidden(true)
    }

    // MARK: - Filmography

    private var filmography: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Text("Filmographie")
                .font(.headline)
                .foregroundStyle(Theme.Palette.textPrimary)
                .padding(.horizontal, Theme.Spacing.m)
            if model.movieCount > 0 && model.seriesCount > 0 {
                Picker("Filtre", selection: $model.selectedFilter.animation(Theme.Motion.fade)) {
                    ForEach(PersonFilter.allCases) { filter in
                        Text(filter.rawValue).tag(filter)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, Theme.Spacing.m)
            }
            if model.filteredCredits.isEmpty {
                Text("Aucun titre disponible dans cette catégorie.")
                    .font(.callout)
                    .foregroundStyle(Theme.Palette.textTertiary)
                    .padding(.horizontal, Theme.Spacing.m)
                    .padding(.vertical, Theme.Spacing.l)
            } else {
                // Each poster zooms into its title page, as everywhere else in the app.
                MobilePosterGrid(items: model.filteredCredits.map { $0.toMediaItem() }, context: "person-\(model.member.id)")
                    .id(model.selectedFilter)
                    .transition(.opacity)
            }
        }
    }
}
