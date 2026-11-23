import SwiftUI

/// Touch source picker: same ranking as Apple TV (`StreamsViewModel`), without focus chrome.
struct MobileStreamsView: View {
    let type: MediaType
    let videoID: String
    let title: String
    var initialStreams: [StreamItem]?
    /// When set, each playable row also offers a download action.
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
                case .loaded where model.displayedStreams.isEmpty:
                    ContentUnavailableView(
                        "Aucune source lisible",
                        systemImage: "line.3.horizontal.decrease.circle",
                        description: Text(filteredEmptyMessage)
                    )
                default:
                    List {
                        if let notice = model.noticeSummary {
                            Section {
                                Text(notice).font(.footnote).foregroundStyle(Theme.Palette.textSecondary)
                            }
                        }
                        ForEach(model.displayedStreams) { stream in
                            streamRow(stream)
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
                        Menu {
                            Button("Lisibles (\(model.playableCount))") { model.filter = .playableOnly }
                            Button("Toutes (\(model.streams.count))") { model.filter = .all }
                            Button("Actualiser", systemImage: "arrow.clockwise") {
                                Task {
                                    await model.load(
                                        type: type, videoID: videoID,
                                        extensions: extensions.activeURLs, forceRefresh: true
                                    )
                                }
                            }
                        } label: {
                            Image(systemName: "line.3.horizontal.decrease.circle")
                        }
                    }
                }
            }
            .task {
                await model.load(type: type, videoID: videoID, extensions: extensions.activeURLs)
            }
        }
    }

    @ViewBuilder
    private func streamRow(_ stream: StreamItem) -> some View {
        HStack(alignment: .top, spacing: Theme.Spacing.s) {
            Text(stream.isNotice ? "INFO" : stream.quality.label)
                .font(.caption.weight(.bold))
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(
                    stream.quality == .uhd ? Theme.Palette.accent : Theme.Palette.surfaceRaised,
                    in: Capsule()
                )
            VStack(alignment: .leading, spacing: 4) {
                Text(stream.isNotice ? stream.fullDescription : stream.parsedTitle)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(stream.isNotice ? 4 : 2)
                Text(metaLine(stream))
                    .font(.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
                if let reason = stream.unplayableReason {
                    Text(reason).font(.caption2).foregroundStyle(Theme.Palette.danger)
                }
                if stream.isPlayable {
                    HStack(spacing: Theme.Spacing.s) {
                        Button("Lecture") {
                            onSelect(stream)
                            dismiss()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Theme.Palette.textPrimary)
                        .foregroundStyle(Theme.Palette.canvas)
                        if let onDownload, extensions.allowsDownload(stream) {
                            Button("Télécharger", systemImage: "arrow.down.circle") {
                                onDownload(stream)
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                    .controlSize(.small)
                    .padding(.top, 4)
                }
            }
        }
        .padding(.vertical, 4)
        .opacity(stream.isPlayable || stream.isNotice ? 1 : 0.55)
    }

    private func metaLine(_ stream: StreamItem) -> String {
        if stream.isNotice { return stream.providerName }
        return [
            stream.isInstant ? "Instantané" : nil,
            stream.hdrBadge,
            stream.audioBadge,
            stream.providerName,
            stream.sizeInfo,
            stream.seedersInfo.map { "\($0) seeders" },
            stream.isHEVC ? "HEVC" : nil,
        ].compactMap { $0 }.joined(separator: " · ")
    }

    private var filteredEmptyMessage: String {
        if let notice = model.noticeSummary {
            return "\(notice)\n\nAjustez les réglages de vos extensions (langue, qualité) pour débloquer la lecture."
        }
        return "\(model.streams.count) source(s) trouvée(s), mais aucune n’est lisible directement sur cet appareil."
    }
}
