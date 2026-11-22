import SwiftUI

/// Offline downloads stay hidden in iPhone 1.0: App Review guideline 5.2.3 forbids saving media from third-party
/// sources. They come back limited to extensions the server allows (ADR 0035). Files already downloaded still play.
enum OfflineDownloads {
    static let isOffered = false
}

/// Confirms audio / subtitle prefs before starting a download (Netflix-style profile prefs).
struct MobileDownloadConfirmView: View {
    let item: MediaItem
    let video: VideoItem?
    let stream: StreamItem
    let onStarted: () -> Void

    @Environment(DownloadStore.self) private var downloads
    @Environment(\.dismiss) private var dismiss
    @State private var preferences = AppPreferences.shared
    @State private var audioLanguage = AppPreferences.shared.preferredAudioLanguage
    @State private var subtitleLanguage = AppPreferences.shared.preferredSubtitleLanguage
    @State private var subtitleMode = AppPreferences.shared.subtitleMode
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Titre", value: item.name)
                    if let video {
                        LabeledContent("Épisode", value: "\(video.code) · \(video.cleanName ?? "")")
                    }
                    LabeledContent("Source", value: stream.parsedTitle)
                    if let size = stream.sizeInfo {
                        LabeledContent("Taille", value: size)
                    }
                    LabeledContent("Qualité", value: stream.quality.label)
                }
                Section {
                    Picker("Langue audio", selection: $audioLanguage) {
                        ForEach(SupportedLanguage.all) { Text($0.name).tag($0.code) }
                    }
                    Picker("Sous-titres", selection: $subtitleMode) {
                        ForEach(SubtitlePreferenceMode.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    if subtitleMode != .off {
                        Picker("Langue des sous-titres", selection: $subtitleLanguage) {
                            ForEach(SupportedLanguage.all) { Text($0.name).tag($0.code) }
                        }
                    }
                } header: {
                    Text("Pistes préférées")
                } footer: {
                    Text("Comme sur Netflix : le fichier est téléchargé entier ; ces préférences choisissent les pistes une fois le fichier prêt.")
                }
                Section {
                    Toggle("Wi‑Fi uniquement", isOn: Binding(
                        get: { downloads.wifiOnly },
                        set: { downloads.wifiOnly = $0 }
                    ))
                        // The app tint is white: a switch that is on would be white on white.
                        .tint(Theme.Palette.match)
                }
                if let errorMessage {
                    Section { Text(errorMessage).foregroundStyle(Theme.Palette.danger) }
                }
            }
            .navigationTitle("Télécharger")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Télécharger") { start() }
                }
            }
        }
    }

    private func start() {
        do {
            try downloads.enqueue(
                item: item,
                video: video,
                stream: stream,
                audioLanguage: audioLanguage,
                subtitleLanguage: subtitleLanguage,
                subtitleMode: subtitleMode
            )
            preferences.preferredAudioLanguage = audioLanguage
            preferences.preferredSubtitleLanguage = subtitleLanguage
            preferences.subtitleMode = subtitleMode
            onStarted()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// List of offline downloads with play / pause / delete.
struct MobileDownloadsView: View {
    @Environment(DownloadStore.self) private var downloads
    @Environment(PlaybackCoordinator.self) private var playback

    var body: some View {
        List {
            Section {
                Toggle("Wi‑Fi uniquement", isOn: Binding(
                    get: { downloads.wifiOnly },
                    set: { downloads.wifiOnly = $0 }
                ))
                    // The app tint is white: a switch that is on would be white on white.
                    .tint(Theme.Palette.match)
            }
            if downloads.downloads.isEmpty {
                ContentUnavailableView(
                    "Aucun téléchargement",
                    systemImage: "arrow.down.circle",
                    description: Text("Choisissez une source sur une fiche, puis « Télécharger ».")
                )
                .listRowBackground(Color.clear)
            } else {
                ForEach(downloads.downloads) { record in
                    downloadRow(record)
                }
            }
        }
        .navigationTitle("Téléchargements")
    }

    @ViewBuilder
    private func downloadRow(_ record: DownloadRecord) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(record.displayTitle).font(.headline)
                    Text(statusLabel(record))
                        .font(.caption)
                        .foregroundStyle(Theme.Palette.textSecondary)
                }
                Spacer()
                actions(record)
            }
            if record.status == .downloading || record.status == .paused {
                ProgressView(value: record.progress)
                    .tint(Theme.Palette.accent)
            }
            if let error = record.errorMessage, record.status == .failed {
                Text(error).font(.caption).foregroundStyle(Theme.Palette.danger)
            }
        }
        .padding(.vertical, 4)
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button("Supprimer", role: .destructive) { downloads.remove(id: record.id) }
        }
    }

    @ViewBuilder
    private func actions(_ record: DownloadRecord) -> some View {
        switch record.status {
        case .ready:
            Button("Lecture") {
                guard let url = downloads.localFileURL(for: record) else { return }
                playback.playDownload(
                    item: record.item,
                    video: record.video,
                    fileURL: url,
                    audioLanguage: record.preferredAudioLanguage,
                    subtitleLanguage: record.preferredSubtitleLanguage,
                    subtitleMode: record.subtitleMode
                )
            }
            .buttonStyle(.borderedProminent)
            .foregroundStyle(Theme.Palette.canvas)
            .controlSize(.small)
        case .downloading:
            Button("Pause", systemImage: "pause.fill") { downloads.pause(id: record.id) }
                .labelStyle(.iconOnly)
        case .paused, .failed, .queued:
            Button("Reprendre", systemImage: "play.fill") { downloads.resume(id: record.id) }
                .labelStyle(.iconOnly)
        }
    }

    private func statusLabel(_ record: DownloadRecord) -> String {
        switch record.status {
        case .queued: return "En file d’attente"
        case .downloading:
            let pct = Int(record.progress * 100)
            return "Téléchargement · \(pct) %"
        case .paused: return "En pause"
        case .ready: return "Prêt · \(record.sourceTitle)"
        case .failed: return "Échec"
        }
    }
}
