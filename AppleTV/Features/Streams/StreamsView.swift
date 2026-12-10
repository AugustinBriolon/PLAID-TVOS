import SwiftUI

/// Manual source picker, ranked best first. Two columns over the title's backdrop: the left one says what is being
/// picked, filters the list and spells out the focused source in full; the right one lists the sources, each row
/// readable at a glance (resolution tile, origin, sound, languages, size, availability).
struct StreamsView: View {
    let type: MediaType
    let videoID: String
    let title: String
    var backdropURL: URL?
    let onSelect: (StreamItem) -> Void

    @State private var model: StreamsViewModel
    @FocusState private var focusedRowID: String?
    @Environment(ExtensionStore.self) private var extensions
    @Environment(\.dismiss) private var dismiss

    init(
        type: MediaType,
        videoID: String,
        title: String,
        backdropURL: URL? = nil,
        initialStreams: [StreamItem]? = nil,
        onSelect: @escaping (StreamItem) -> Void
    ) {
        self.type = type
        self.videoID = videoID
        self.title = title
        self.backdropURL = backdropURL
        self.onSelect = onSelect
        _model = State(initialValue: StreamsViewModel(initialStreams: initialStreams,
                                                       audioLanguage: AppPreferences.shared.preferredAudioLanguage))
    }

    var body: some View {
        // The cover is the screen inside its safe margins, whatever the content holds: both columns are cut to
        // that area, so no title or list length can push the box off the television.
        GeometryReader { area in
            let layout = SourcePickerLayout(available: area.size.width)
            HStack(alignment: .top, spacing: layout.gap) {
                // Each column is a focus section as tall as the screen: « left » from any source reaches the sidebar
                // even when nothing in it faces the source (one source at the top, « Actualiser » at the bottom).
                sidebar
                    .frame(width: layout.sidebarWidth, height: area.size.height, alignment: .topLeading)
                    .focusSection()
                content
                    .frame(width: layout.listWidth, height: area.size.height, alignment: .top)
                    .focusSection()
            }
            .frame(width: area.size.width, height: area.size.height, alignment: .topLeading)
            // The page opens on the best source, not on the first filter of the sidebar.
            .defaultFocus($focusedRowID, model.visibleRows.first?.id)
        }
        .background { background }
        .task { await model.load(type: type, videoID: videoID, extensions: extensions.activeURLs) }
    }

    // MARK: Background

    /// The title's backdrop, pushed back: darker on the left where the text sits, so the page keeps its context
    /// without competing with the rows.
    private var background: some View {
        ZStack {
            Theme.Palette.canvas
            BakedBackdrop(url: backdropURL, dimming: 0.45)
            LinearGradient(
                colors: [Theme.Palette.canvas.opacity(0.97), Theme.Palette.canvas.opacity(0.82)],
                startPoint: .leading, endPoint: .trailing
            )
        }
        .ignoresSafeArea()
    }

    // MARK: Sidebar

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text("Sources")
                    .font(Theme.Typography.caption.weight(.semibold))
                    .textCase(.uppercase)
                    .tracking(2)
                    .foregroundStyle(Theme.Palette.textTertiary)
                Text(title)
                    .font(Theme.Typography.pageTitle)
                    .tracking(Theme.Typography.displayTracking)
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                if model.state == .loaded, !model.rows.isEmpty {
                    Text(summary)
                        .font(Theme.Typography.caption)
                        .foregroundStyle(Theme.Palette.textSecondary)
                }
            }

            if !model.facets.isEmpty {
                VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                    ForEach(model.facets, id: \.facet) { entry in
                        Button {
                            model.facet = entry.facet
                        } label: {
                            HStack {
                                Text(entry.facet.label)
                                Spacer(minLength: Theme.Spacing.m)
                                Text("\(entry.count)").monospacedDigit()
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(ChipButtonStyle(isSelected: model.facet == entry.facet))
                    }
                }
            }

            Spacer(minLength: 0)

            if let focused = model.visibleRows.first(where: { $0.id == focusedRowID }) {
                SourceDetailsPanel(row: focused)
                    .transition(.opacity)
            }

            if model.state == .loaded {
                Button {
                    Task {
                        await model.load(type: type, videoID: videoID, extensions: extensions.activeURLs, forceRefresh: true)
                    }
                } label: {
                    Label("Actualiser", systemImage: "arrow.clockwise")
                }
                .buttonStyle(PillButtonStyle())
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .animation(Theme.Motion.fade, value: focusedRowID)
    }

    /// "24 sources lisibles · jusqu’en 4K Dolby Vision".
    private var summary: String {
        let count = model.rows.count
        let best = model.rows.first.map { [$0.resolutionLabel, $0.rangeLabel == "SDR" ? nil : $0.rangeLabel] }
            .map { $0.compactMap { $0 }.joined(separator: " ") }
        let head = "\(count) source\(count > 1 ? "s" : "") lisible\(count > 1 ? "s" : "")"
        return [head, best.map { "jusqu’en \($0)" }].compactMap { $0 }.joined(separator: " · ")
    }

    // MARK: List

    @ViewBuilder
    private var content: some View {
        switch model.state {
        case .idle, .loading:
            StateView(kind: .loading("Interrogation de vos extensions…"))
        case .loaded where model.streams.isEmpty:
            StateView(kind: .empty(
                symbol: "antenna.radiowaves.left.and.right.slash",
                title: "Aucune source trouvée",
                message: extensions.activeURLs.isEmpty
                    ? "Aucune bande-annonce trouvée. Ajoutez une extension dans Réglages pour d'autres sources."
                    : "Vos extensions n’ont renvoyé aucun flux pour ce contenu."
            ))
        case .loaded where model.rows.isEmpty:
            StateView(kind: .empty(symbol: "play.slash", title: "Aucune source lisible", message: filteredEmptyMessage))
        default:
            ScrollView {
                LazyVStack(spacing: Theme.Spacing.m) {
                    ForEach(model.visibleRows) { row in
                        Button {
                            onSelect(row.stream)
                            dismiss()
                        } label: {
                            SourceRow(
                                row: row,
                                isRecommended: row.id == model.recommendedID,
                                sizeFraction: model.sizeFraction(row)
                            )
                        }
                        .buttonStyle(CardFocusStyle(showsRing: true, focusScale: Theme.Motion.rowFocusScale, maxTiltDegrees: 0))
                        .focused($focusedRowID, equals: row.id)
                        .accessibilityLabel(row.accessibilityLabel)
                    }
                }
                .padding(.vertical, Theme.Spacing.m)
                .padding(.horizontal, Theme.Spacing.s)
            }
            .scrollClipDisabled()
        }
    }

    private var filteredEmptyMessage: String {
        if let notice = model.noticeSummary {
            return "\(notice)\n\nAjustez les réglages de vos extensions (langue, qualité) pour débloquer la lecture."
        }
        return "\(model.streams.count) source(s) trouvée(s), mais aucune n'est lisible directement sur Apple TV (format ou type de source non pris en charge)."
    }
}

// MARK: - Row

private struct SourceRow: View {
    let row: SourcePresentation
    let isRecommended: Bool
    let sizeFraction: Double

    private var specLabels: some View {
        ForEach(row.specs, id: \.self) { spec in
            Label(spec.text, systemImage: spec.symbol).lineLimit(1).fixedSize(horizontal: true, vertical: false)
        }
    }

    var body: some View {
        HStack(spacing: Theme.Spacing.l) {
            ResolutionTile(row: row)

            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                HStack(spacing: Theme.Spacing.s) {
                    Text(row.headline)
                        .font(Theme.Typography.cardTitle)
                        .foregroundStyle(Theme.Palette.textPrimary)
                        .lineLimit(1)
                    if isRecommended {
                        Text("Recommandée")
                            .font(Theme.Typography.caption.weight(.semibold))
                            .foregroundStyle(Theme.Palette.match)
                            .padding(.horizontal, Theme.Spacing.s)
                            .padding(.vertical, Theme.Spacing.xxs)
                            .background(Theme.Palette.match.opacity(0.16), in: Capsule())
                    }
                }
                if !row.specs.isEmpty {
                    // One line when the three facts fit; otherwise two, never a cut word (« Anglai… »).
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: Theme.Spacing.l) { specLabels }
                        VStack(alignment: .leading, spacing: Theme.Spacing.xxs) { specLabels }
                    }
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
                }
                if !row.warnings.isEmpty {
                    Label(row.warnings.joined(separator: " · "), systemImage: "exclamationmark.triangle.fill")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(Theme.Palette.warning)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: Theme.Spacing.m)

            SizeColumn(row: row, fraction: sizeFraction)
        }
        .padding(.horizontal, Theme.Spacing.l)
        .padding(.vertical, Theme.Spacing.m)
        .frame(maxWidth: .infinity, minHeight: 124, alignment: .leading)
        .accessibilityElement(children: .combine)
        .background(Theme.Palette.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
    }
}

/// "4K / Dolby Vision": the two facts that decide a source first, tinted by dynamic range.
private struct ResolutionTile: View {
    let row: SourcePresentation

    private var tint: Color? { row.tone.tint }

    var body: some View {
        VStack(spacing: Theme.Spacing.xxs) {
            Text(row.resolutionLabel)
                .font(Theme.Typography.rowTitle)
                .monospacedDigit()
            if let range = row.rangeLabel {
                Text(range)
                    .font(Theme.Typography.tileCaption)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .foregroundStyle(tint ?? Theme.Palette.textPrimary)
        .frame(width: 148, height: 92)
        .background(
            (tint ?? .white).opacity(tint == nil ? 0.08 : 0.14),
            in: RoundedRectangle(cornerRadius: Theme.Radius.button, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: Theme.Radius.button, style: .continuous)
                .strokeBorder((tint ?? .white).opacity(tint == nil ? 0.12 : 0.35), lineWidth: 1)
        }
    }
}

/// Size as a number and as a bar (relative to the largest source), then how fast it starts.
private struct SizeColumn: View {
    let row: SourcePresentation
    let fraction: Double

    var body: some View {
        VStack(alignment: .trailing, spacing: Theme.Spacing.xs) {
            Text(row.sizeLabel ?? "—")
                .font(Theme.Typography.meta)
                .foregroundStyle(Theme.Palette.textPrimary)
            Capsule()
                .fill(Theme.Palette.surfaceRaised)
                .frame(height: 6)
                .overlay(alignment: .trailing) {
                    GeometryReader { proxy in
                        Capsule()
                            .fill(Theme.Palette.textSecondary)
                            .frame(width: max(6, proxy.size.width * fraction))
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                }
                .opacity(row.sizeLabel == nil ? 0 : 1)
            if row.isPackSize {
                Text("taille du pack")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Palette.textTertiary)
            } else if let availability = row.availability {
                Label(availability, systemImage: row.isInstant ? "bolt.fill" : "person.2.fill")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(row.isInstant ? Theme.Palette.match : Theme.Palette.textTertiary)
            }
        }
        .frame(width: 210)
    }
}

/// Everything the row leaves out, for the focused source: the raw release name and the technical leftovers.
private struct SourceDetailsPanel: View {
    let row: SourcePresentation

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Text(row.release.releaseName)
                .font(Theme.Typography.rawName)
                .foregroundStyle(Theme.Palette.textSecondary)
                .lineLimit(4)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(row.details, id: \.self) { detail in
                HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.s) {
                    Text(detail.label)
                        .foregroundStyle(Theme.Palette.textTertiary)
                        .frame(width: 150, alignment: .leading)
                    Text(detail.value)
                        .foregroundStyle(Theme.Palette.textSecondary)
                        .lineLimit(2)
                }
                .font(Theme.Typography.caption)
            }
        }
        .padding(Theme.Spacing.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.Palette.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.panel, style: .continuous))
    }
}
