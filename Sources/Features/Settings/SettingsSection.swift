/// Settings pages, shared by the Apple TV sidebar and the iPhone settings list.
enum SettingsSection: CaseIterable, Identifiable {
    case account, metadata, playback, extensions, about

    var id: Self { self }

    var title: String {
        switch self {
        case .account: "Compte & synchronisation"
        case .metadata: "Métadonnées"
        case .playback: "Lecture & audio"
        case .extensions: "Extensions"
        case .about: "À propos"
        }
    }

    var symbol: String {
        switch self {
        case .account: "icloud.fill"
        case .metadata: "globe"
        case .playback: "speaker.wave.2.fill"
        case .extensions: "puzzlepiece.extension.fill"
        case .about: "info.circle.fill"
        }
    }
}
