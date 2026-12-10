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
        _model = State(initialValue: StreamsViewModel(initialStreams: initialStreams,
                                                       audioLanguage: AppPreferences.shared.preferredAudioLanguage))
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
                        if model.rows.count > 1 || !targets.isEmpty {
                            filterBar
                                .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
                                .listRowSeparator(.hidden)
                        }
                        let listed = model.filters.apply(to: model.rows)
                        ForEach(listed.shown) { row in
                            sourceRow(row)
                                .listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16))
                        }
                        if listed.hidden > 0, let target = model.filters.target {
                            Button {
                                model.filters.showsIncompatible = true
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(listed.hidden) source\(listed.hidden > 1 ? "s" : "") que « \(target.name) » ne lit pas")
                                        .foregroundStyle(Theme.Palette.textSecondary)
                                    Text("Tout afficher").foregroundStyle(Theme.Palette.info)
                                }
                                .font(.subheadline)
                            }
                            .listRowSeparator(.hidden)
                        }
                        if listed.shown.isEmpty, listed.hidden == 0 {
                            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                                Text("Aucune source ne correspond à ces filtres.")
                                    .foregroundStyle(Theme.Palette.textSecondary)
                                Button("Effacer les filtres") { model.filters = SourceFilters(target: model.filters.target) }
                            }
                            .font(.subheadline)
                            .listRowSeparator(.hidden)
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

    /// TVs this phone cast to: a source list can be read for one of them.
    private var targets: [CastDeviceMemory.Device] { CastDeviceMemory.shared.devices }

    /// Quality, sound, French and the screen it will play on. A choice is offered only when it lists something.
    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Theme.Spacing.xs) {
                let qualities = [StreamQuality.uhd, .fullHD, .hd720, .sd].filter { quality in model.count { $0.quality = quality } > 0 }
                if qualities.count > 1 || model.filters.quality != nil {
                    Menu {
                        option("Toutes", count: model.count { $0.quality = nil }, isOn: model.filters.quality == nil) { model.filters.quality = nil }
                        ForEach(qualities, id: \.self) { quality in
                            option(quality.label, count: model.count { $0.quality = quality }, isOn: model.filters.quality == quality) {
                                model.filters.quality = quality
                            }
                        }
                    } label: {
                        chip(model.filters.quality?.label ?? "Qualité", isOn: model.filters.quality != nil, opensMenu: true)
                    }
                }
                let sounds = SourceSound.allCases.filter { sound in model.count { $0.sound = sound } > 0 }
                if !sounds.isEmpty || model.filters.sound != nil {
                    Menu {
                        option("Tous", count: model.count { $0.sound = nil }, isOn: model.filters.sound == nil) { model.filters.sound = nil }
                        ForEach(sounds, id: \.self) { sound in
                            option(sound.label, count: model.count { $0.sound = sound }, isOn: model.filters.sound == sound) {
                                model.filters.sound = sound
                            }
                        }
                    } label: {
                        chip(model.filters.sound?.label ?? "Son", isOn: model.filters.sound != nil, opensMenu: true)
                    }
                }
                let french = model.count { $0.frenchOnly = true }
                if model.filters.frenchOnly || (french > 0 && french < model.count { $0.frenchOnly = false }) {
                    Button { model.filters.frenchOnly.toggle() } label: {
                        chip("Français", isOn: model.filters.frenchOnly, opensMenu: false)
                    }
                    .buttonStyle(.plain)
                }
                if !targets.isEmpty {
                    Menu {
                        option("Cet iPhone", count: nil, isOn: model.filters.target == nil) { setTarget(nil) }
                        ForEach(targets, id: \.id) { device in
                            option(device.name, count: nil, isOn: model.filters.target?.id == device.id) { setTarget(device) }
                        }
                    } label: {
                        chip(model.filters.target.map { "Pour \($0.name)" } ?? "Cet iPhone", isOn: model.filters.target != nil,
                             opensMenu: true, symbol: model.filters.target == nil ? "iphone" : "tv")
                    }
                }
            }
            .padding(.horizontal, 16)
        }
        .onAppear {
            guard model.filters.target == nil, let id = UserDefaults.standard.string(forKey: Self.targetKey) else { return }
            model.filters.target = targets.first { $0.id == id }
        }
    }

    private static let targetKey = "sourceListTarget"

    /// The screen the list is read for, kept for the next film.
    private func setTarget(_ device: CastDeviceMemory.Device?) {
        model.filters.target = device
        model.filters.showsIncompatible = false
        UserDefaults.standard.set(device?.id, forKey: Self.targetKey)
    }

    private func option(_ label: String, count: Int?, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            if isOn { Label(label, systemImage: "checkmark") } else { Text(label) }
            if let count { Text("\(count) source\(count > 1 ? "s" : "")") }
        }
    }

    private func chip(_ label: String, isOn: Bool, opensMenu: Bool, symbol: String? = nil) -> some View {
        HStack(spacing: 4) {
            if let symbol { Image(systemName: symbol) }
            Text(label).lineLimit(1).truncationMode(.tail)
            if opensMenu { Image(systemName: "chevron.down").font(.caption2.weight(.bold)) }
        }
        .font(.subheadline.weight(.semibold))
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        // A long TV name shortens rather than pushing the chip off screen.
        .frame(maxWidth: 240)
        .fixedSize(horizontal: false, vertical: true)
        .foregroundStyle(isOn ? Color.black : Theme.Palette.textPrimary)
        .background(isOn ? Color.white : Theme.Palette.surfaceRaised, in: Capsule())
        .contentShape(Capsule())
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
                        // Only what needs saying: with a TV chosen, every other row plays on it.
                        if let verdict = model.filters.verdict(for: row), verdict != .plays {
                            Text("\(Image(systemName: verdict.symbol)) \(compatibility(verdict, row: row))")
                                .font(.caption)
                                .foregroundStyle(verdict.ink)
                                .lineLimit(1)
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

    /// The chip names the TV: the row only says what about this source.
    private func compatibility(_ verdict: CastVerdict, row: SourcePresentation) -> String {
        let format = CastMedia(release: row.release).label
        return switch verdict {
        case .plays: "Compatible"
        case .mayPlay: "Selon le modèle de la TV : \(format)"
        case .cannot: "Ne passe pas : \(format)"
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

extension View {
    /// Debug builds only: `PLAID_DEBUG_SOURCES=demo|few|one` replaces the app with the source list over a black
    /// screen, filled with `SourceFixtures`, to check its filters without an extension.
    @ViewBuilder
    func debugSourceList() -> some View {
        #if DEBUG
        if let kind = ProcessInfo.processInfo.environment["PLAID_DEBUG_SOURCES"] {
            Color.black.ignoresSafeArea().sheet(isPresented: .constant(true)) {
                MobileStreamsView(type: .movie, videoID: "debug", title: "Film de test",
                                  initialStreams: SourceFixtures.streams(kind)) { _ in }
            }
        } else {
            self
        }
        #else
        self
        #endif
    }
}
