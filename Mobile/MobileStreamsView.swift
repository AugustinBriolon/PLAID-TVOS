import SwiftUI

/// Touch source picker: same ranking as Apple TV (`StreamsViewModel`), without focus chrome.
struct MobileStreamsView: View {
    let type: MediaType
    let videoID: String
    let title: String
    var initialStreams: [StreamItem]?
    var onDownload: ((StreamItem) -> Void)?
    let onSelect: (StreamItem) -> Void

    @State private var model: StreamsViewModel
    @Environment(ExtensionStore.self) private var extensions
    @Environment(\.dismiss) private var dismiss

    init(
        type: MediaType,
        videoID: String,
        title: String,
        initialStreams: [StreamItem]? = nil,
        onDownload: ((StreamItem) -> Void)? = nil,
        onSelect: @escaping (StreamItem) -> Void
    ) {
        self.type = type
        self.videoID = videoID
        self.title = title
        self.initialStreams = initialStreams
        self.onDownload = onDownload
        self.onSelect = onSelect
        _model = State(initialValue: StreamsViewModel(initialStreams: initialStreams))
    }

    var body: some View {
        NavigationStack {
            Group {
                switch model.state {
                case .idle, .loading:
                    ProgressView("Interrogation de vos extensions…")
                case .loaded where model.streams.isEmpty:
                    ContentUnavailableView(
                        "Aucune source trouvée",
                        systemImage: "antenna.radiowaves.left.and.right.slash",
                        description: Text(extensions.activeURLs.isEmpty
                            ? "Ajoutez une extension depuis votre espace compte."
                            : "Vos extensions n’ont renvoyé aucun flux pour ce contenu.")
                    )
                case .loaded where model.rows.isEmpty:
                    ContentUnavailableView(
                        "Aucune source lisible",
                        systemImage: "play.slash",
                        description: Text(filteredEmptyMessage)
                    )
                default:
                    List {
                        if let notice = model.noticeSummary {
                            Section {
                                Text(notice).font(.footnote).foregroundStyle(Theme.Palette.textSecondary)
                            }
                        }
                        if !model.facets.isEmpty {
                            facetBar
                                .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
                                .listRowSeparator(.hidden)
                        }
                        ForEach(model.visibleRows) { row in
                            sourceRow(row)
                                .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16))
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("Sources")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    if model.state == .loaded {
                        Button {
                            Task {
                                await model.load(
                                    type: type, videoID: videoID,
                                    extensions: extensions.activeURLs, forceRefresh: true
                                )
                            }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                        .accessibilityLabel("Actualiser")
                    }
                }
            }
            .task {
                await model.load(type: type, videoID: videoID, extensions: extensions.activeURLs)
            }
        }
    }

    private var facetBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(model.facets, id: \.facet) { entry in
                    let isSelected = model.facet == entry.facet
                    Button {
                        model.facet = entry.facet
                    } label: {
                        Text("\(entry.facet.label)  \(Text("\(entry.count)").foregroundStyle(isSelected ? .black.opacity(0.6) : Theme.Palette.textTertiary))")
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .foregroundStyle(isSelected ? Color.black : Theme.Palette.textPrimary)
                            .background(isSelected ? Color.white : Theme.Palette.surfaceRaised, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private func sourceRow(_ row: SourcePresentation) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Button {
                onSelect(row.stream)
                dismiss()
            } label: {
                HStack(alignment: .center, spacing: 12) {
                    resolutionTile(row)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(row.headline)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Theme.Palette.textPrimary)
                                .lineLimit(1)
                            if row.id == model.recommendedID {
                                Text("Recommandée")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(Theme.Palette.match)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Theme.Palette.match.opacity(0.16), in: Capsule())
                                    .layoutPriority(1)
                            }
                        }
                        if !row.specs.isEmpty {
                            row.specs.reduce(Text("")) { line, spec in
                                Text("\(line)\(Image(systemName: spec.symbol)) \(spec.text)   ")
                            }
                            .font(.caption)
                            .foregroundStyle(Theme.Palette.textSecondary)
                            .lineLimit(2)
                        }
                        if !row.warnings.isEmpty {
                            Label(row.warnings.joined(separator: " · "), systemImage: "exclamationmark.triangle.fill")
                                .font(.caption)
                                .foregroundStyle(Theme.Palette.warning)
                                .lineLimit(2)
                        }
                    }
                    Spacer(minLength: 8)
                    VStack(alignment: .trailing, spacing: 4) {
                        Text(row.sizeLabel ?? "—")
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(Theme.Palette.textPrimary)
                        if row.isPackSize {
                            Text("pack").font(.caption2).foregroundStyle(Theme.Palette.textTertiary)
                        } else if let availability = row.availability {
                            Label(availability, systemImage: row.isInstant ? "bolt.fill" : "person.2.fill")
                                .labelStyle(.titleAndIcon)
                                .font(.caption2)
                                .foregroundStyle(row.isInstant ? Theme.Palette.match : Theme.Palette.textTertiary)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(row.accessibilityLabel)

            if let onDownload, extensions.allowsDownload(row.stream) {
                Button {
                    onDownload(row.stream)
                } label: {
                    Image(systemName: "arrow.down.circle")
                        .font(.title3)
                        .foregroundStyle(Theme.Palette.textSecondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Télécharger")
            }
        }
        .contextMenu {
            Text(row.release.releaseName)
            ForEach(row.details, id: \.self) { detail in
                Text("\(detail.label) : \(detail.value)")
            }
        }
    }

    private func resolutionTile(_ row: SourcePresentation) -> some View {
        let tint = row.tone.tint
        return VStack(spacing: 1) {
            Text(row.resolutionLabel)
                .font(.subheadline.weight(.bold))
                .monospacedDigit()
            if let range = row.rangeLabel {
                Text(range)
                    .font(.system(size: 9, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .foregroundStyle(tint ?? Theme.Palette.textPrimary)
        .frame(width: 64, height: 44)
        .background((tint ?? .white).opacity(tint == nil ? 0.08 : 0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder((tint ?? .white).opacity(tint == nil ? 0.12 : 0.35), lineWidth: 1)
        }
    }

    private var filteredEmptyMessage: String {
        if let notice = model.noticeSummary {
            return "\(notice)\n\nAjustez les réglages de vos extensions (langue, qualité) pour débloquer la lecture."
        }
        return "\(model.streams.count) source(s) trouvée(s), mais aucune n’est lisible directement sur cet appareil."
    }
}
