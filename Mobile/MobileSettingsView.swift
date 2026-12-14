import SwiftUI

/// Settings for a signed-in account: the Apple TV's pages (`SettingsSection`), as a touch list with sub-pages.
struct MobileSettingsView: View {
    @Environment(AuthService.self) private var auth
    @Environment(ProfileStore.self) private var profiles
    @Environment(ExtensionStore.self) private var extensions
    @Environment(DownloadStore.self) private var downloads
    @Environment(CloudSyncEngine.self) private var syncEngine
    @Environment(\.dismiss) private var dismiss
    @State private var showsProfiles = false
    @State private var showsPaywall = false
    @State private var showsNotifications = false
    @State private var showsPairTV = false
    @State private var confirmsSignOut = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: Theme.Spacing.s) {
                        ProfileAvatarView(avatar: profiles.active.avatar, size: 44)
                        VStack(alignment: .leading) {
                            Text(auth.accountEmail ?? "").font(.headline)
                            Text("Offre \(MobileSettingsView.planName(auth.plan)) · \(profiles.active.name)")
                                .font(.subheadline).foregroundStyle(Theme.Palette.textSecondary)
                        }
                    }
                    .padding(.vertical, Theme.Spacing.xxs)
                    Button {
                        showsProfiles = true
                    } label: {
                        Label("Changer de profil", systemImage: AppTab.profiles.symbol)
                    }
                    Button {
                        showsPaywall = true
                    } label: {
                        Label("Offres et abonnement", systemImage: "sparkles")
                    }
                }
                Section {
                    // Also on Ma liste's bell; Réglages is where people look for it.
                    Button {
                        showsNotifications = true
                    } label: {
                        Label("Notifications", systemImage: "bell")
                    }
                    if extensions.offersDownloads || !downloads.downloads.isEmpty {
                        NavigationLink {
                            MobileDownloadsView()
                        } label: {
                            Label("Téléchargements", systemImage: "arrow.down.circle")
                        }
                    }
                    sectionLink(.playback)
                    sectionLink(.metadata)
                }
                Section {
                    Button {
                        showsPairTV = true
                    } label: {
                        Label("Connecter une Apple TV", systemImage: "appletv")
                    }
                    sectionLink(.account)
                    sectionLink(.extensions)
                    NavigationLink {
                        MobileLetterboxdView()
                    } label: {
                        Label("Letterboxd", systemImage: "film.stack")
                    }
                }
                Section {
                    NavigationLink {
                        MobileReportView(kind: .bug)
                    } label: {
                        Label("Signaler un problème", systemImage: "ladybug")
                    }
                    NavigationLink {
                        MobileReportView(kind: .idea)
                    } label: {
                        Label("Proposer une idée", systemImage: "lightbulb")
                    }
                    sectionLink(.about)
                }
                Section {
                    Button("Se déconnecter", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
                        confirmsSignOut = true
                    }
                    .foregroundStyle(Theme.Palette.danger)
                }
            }
            .navigationTitle("Réglages")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("OK") { dismiss() } }
            }
            .onChange(of: auth.isAuthenticated) { _, signedIn in if !signedIn { dismiss() } }
            .fullScreenCover(isPresented: $showsProfiles) {
                MobileProfilesView { showsProfiles = false }
            }
            .sheet(isPresented: $showsNotifications) { NotificationSettingsView() }
            .sheet(isPresented: $showsPairTV) { MobilePairTVView(auth: auth) }
            .fullScreenCover(isPresented: $showsPaywall) {
                MobileSubscriptionPaywallView()
            }
            .alert("Se déconnecter ?", isPresented: $confirmsSignOut) {
                Button("Annuler", role: .cancel) {}
                Button("Se déconnecter", role: .destructive) {
                    // Token first, so nothing pushes the emptied household to the account.
                    auth.logout()
                    syncEngine.clearLocalHousehold()
                }
            } message: {
                Text("Les profils, Ma liste et la progression de cet appareil seront retirés. Ils restent sur votre compte.")
            }
        }
    }

    @ViewBuilder
    private func page(_ section: SettingsSection) -> some View {
        switch section {
        case .account: MobileAccountSettings()
        case .metadata: MobileMetadataSettings()
        case .playback: MobilePlaybackSettings()
        case .extensions: MobileExtensionSettings()
        case .about: MobileAboutSettings()
        }
    }

    private func sectionLink(_ section: SettingsSection) -> some View {
        NavigationLink {
            page(section).navigationTitle(section.title).navigationBarTitleDisplayMode(.inline)
        } label: {
            Label(section.title, systemImage: section.symbol)
        }
    }

    static func planName(_ plan: PlaidPlan) -> String {
        switch plan {
        case .free: "Free"
        case .pro: "Pro"
        case .ultra: "Ultra"
        }
    }
}

// MARK: - Compte & synchronisation

private struct MobileAccountSettings: View {
    @Environment(AuthService.self) private var auth
    @Environment(CloudSyncEngine.self) private var syncEngine
    @State private var confirmsDeletion = false
    @State private var errorMessage: String?

    var body: some View {
        List {
            Section("Compte") {
                LabeledContent("E-mail", value: auth.accountEmail ?? "")
                LabeledContent("Offre", value: MobileSettingsView.planName(auth.plan))
            }
            Section {
                Button(syncEngine.isSyncing ? "Synchronisation…" : "Synchroniser maintenant") { Task { await syncEngine.sync() } }
                    .disabled(syncEngine.isSyncing)
            } header: {
                Text("Synchronisation")
            } footer: {
                if let error = syncEngine.syncError {
                    Text(error).foregroundStyle(Theme.Palette.danger)
                } else if let notice = syncEngine.syncNotice {
                    Text(notice)
                } else if !auth.limits.cloudSync {
                    Text("Ma liste et la progression restent sur cet appareil avec l’offre Free. Les extensions, elles, se synchronisent.")
                } else if let date = syncEngine.lastSyncDate {
                    Text("Dernière synchronisation \(date.formatted(.relative(presentation: .named))).")
                }
            }
            Section {
                ForEach(auth.devices) { device in
                    HStack(spacing: Theme.Spacing.s) {
                        Image(systemName: device.systemSymbol).frame(width: 28).foregroundStyle(Theme.Palette.textSecondary)
                        VStack(alignment: .leading) {
                            Text(device.name)
                            Text([device.model, device.lastSeen.map { "vu \($0.formatted(.relative(presentation: .named)))" }]
                                .compactMap { $0 }.joined(separator: " · "))
                                .font(.caption).foregroundStyle(Theme.Palette.textSecondary)
                        }
                        Spacer()
                        if device.isCurrent { Text("Cet appareil").font(.caption).foregroundStyle(Theme.Palette.info) }
                    }
                    .accessibilityElement(children: .combine)
                }
            } header: {
                Text("Appareils connectés")
            } footer: {
                Text("Pour déconnecter un appareil, ouvrez votre espace en ligne sur \(auth.portalHost).")
            }
            Section {
                Button("Supprimer le compte", role: .destructive) { confirmsDeletion = true }
                    .foregroundStyle(Theme.Palette.danger)
            } footer: {
                if let errorMessage { Text(errorMessage).foregroundStyle(Theme.Palette.danger) }
            }
        }
        .task { await auth.refreshDevices() }
        .alert("Supprimer définitivement le compte ?", isPresented: $confirmsDeletion) {
            Button("Annuler", role: .cancel) {}
            Button("Supprimer le compte", role: .destructive) {
                Task {
                    do {
                        try await auth.deleteAccount()
                        syncEngine.clearLocalHousehold()
                    } catch {
                        errorMessage = error.localizedDescription
                    }
                }
            }
        } message: {
            Text("Profils, Ma liste, progression et appareils synchronisés seront effacés immédiatement. Cette action est définitive.")
        }
    }
}

// MARK: - Métadonnées, Lecture & audio

private struct LanguagePicker: View {
    let title: String
    @Binding var code: String

    var body: some View {
        Picker(title, selection: $code) {
            ForEach(SupportedLanguage.all) { Text($0.name).tag($0.code) }
        }
    }
}

private struct MobileMetadataSettings: View {
    @State private var preferences = AppPreferences.shared

    var body: some View {
        List {
            Section {
                LanguagePicker(title: "Langue des métadonnées", code: $preferences.metadataLanguage)
            } footer: {
                Text("Titres, résumés et castings fournis par TMDB.")
            }
            Section {
                Toggle("Masquer les spoilers", isOn: $preferences.hideSpoilers)
                    .tint(Theme.Palette.match)
            } footer: {
                Text("Floute l’image des épisodes pas encore commencés : elle dévoile souvent l’intrigue.")
            }
            Section {
                Toggle("Griser les titres vus", isOn: $preferences.dimSeenTitles)
                    .tint(Theme.Palette.match)
            } footer: {
                Text("Les affiches des films et séries déjà vus s’effacent pour laisser ressortir le reste.")
            }
        }
    }
}

private struct MobilePlaybackSettings: View {
    @State private var preferences = AppPreferences.shared

    var body: some View {
        List {
            Section {
                LanguagePicker(title: "Langue audio préférée", code: $preferences.preferredAudioLanguage)
            } footer: {
                Text("Piste sonore choisie au lancement d’une vidéo.")
            }
            Section {
                Picker("Activation des sous-titres", selection: $preferences.subtitleMode) {
                    ForEach(SubtitlePreferenceMode.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                if preferences.subtitleMode != .off {
                    LanguagePicker(title: "Langue des sous-titres", code: $preferences.preferredSubtitleLanguage)
                }
            } footer: {
                Text(subtitleFooter)
            }
            Section {
                Toggle("Style du système", isOn: $preferences.useSystemCaptions)
                    .tint(Theme.Palette.match)
                if !preferences.useSystemCaptions {
                    Picker("Taille", selection: $preferences.subtitleSize) {
                        ForEach(SubtitleSize.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    Toggle("Fond sombre", isOn: $preferences.subtitleBackground)
                        // The app tint is white: a switch that is on would be white on white.
                        .tint(Theme.Palette.match)
                }
                SubtitlePreview(style: SystemCaptionStyle.resolved(preferences), screen: screen)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            } header: {
                Text("Apparence des sous-titres")
            } footer: {
                Text("Style du système : couleurs et taille de Réglages > Accessibilité > Sous-titres. S’applique aux sous-titres en texte, à la prochaine lecture. Les sous-titres en image gardent leur taille d’origine. Aperçu à taille réelle en paysage.")
            }
            Section {
                Picker("Épisode suivant automatique", selection: $preferences.upNextCountdown) {
                    ForEach(UpNext.countdownChoices, id: \.self) { Text($0.countdownTitle).tag($0) }
                }
            } footer: {
                Text("Délai avant le lancement de l’épisode suivant pendant le générique. Désactivé, il ne part qu’à votre demande.")
            }
            Section {
                Toggle("Vidéo en AirPlay", isOn: $preferences.airPlayVideo)
                    .tint(Theme.Palette.match)
            } footer: {
                Text("Envoie le film en pleine qualité vers une TV AirPlay, image et son, sans recopie d’écran. Gardez l’iPhone allumé dans Plaid, sur le même Wi-Fi. Désactivé, AirPlay n’envoie que le son. Sur Apple TV, « Lire sur… » et l’app Plaid restent le plus fluide.")
            }
            Section {
                ShareLink(item: CastDiagnosticFile(), preview: SharePreview("Diagnostic du cast")) {
                    Label("Exporter le diagnostic du cast", systemImage: "doc.text.magnifyingglass")
                }
            } footer: {
                Text("Si un Chromecast ne lit pas, envoyez ce fichier au support juste après l’essai, sans fermer Plaid. Les adresses des sources y sont masquées.")
            }
        }
    }

    private var screen: SubtitleStyle.Screen { UIDevice.current.userInterfaceIdiom == .pad ? .tablet : .phone }

    private var subtitleFooter: String {
        switch preferences.subtitleMode {
        case .auto: "Sous-titres complets si l’audio est étranger, forcés si l’audio est déjà dans votre langue."
        case .alwaysOn: "Sous-titres toujours activés dans votre langue, quel que soit l’audio."
        case .off: "Aucun sous-titre par défaut ; ils restent activables pendant la lecture."
        }
    }
}

// MARK: - Extensions

/// Also opened from a title page that has no extension to play it (ADR 0092).
struct MobileExtensionSettings: View {
    @Environment(ExtensionStore.self) private var extensions
    @Environment(AuthService.self) private var auth
    @Environment(CloudSyncEngine.self) private var syncEngine
    @State private var preferences = AppPreferences.shared
    @State private var addsExtension = false
    @State private var newURL = ""
    @State private var pendingRemoval: String?
    @State private var isWorking = false
    @State private var errorMessage: String?

    var body: some View {
        List {
            Section {
                Toggle(isOn: $preferences.showWatchProviders) {
                    VStack(alignment: .leading) {
                        Text("Disponibilité plateformes")
                        Text("Netflix, Disney+, Prime… sur la fiche (JustWatch)").font(.caption).foregroundStyle(Theme.Palette.textSecondary)
                    }
                }
                    // The app tint is white: a switch that is on would be white on white.
                    .tint(Theme.Palette.match)
            } header: {
                Text("Incluse")
            }
            Section {
                ForEach(extensions.urls, id: \.self) { url in
                    Toggle(isOn: Binding(get: { extensions.isEnabled(url) }, set: { _ in extensions.toggle(url) })) {
                        VStack(alignment: .leading) {
                            Text(ExtensionStore.displayTitle(url))
                            Text(ExtensionStore.maskedDisplay(url)).font(.caption).foregroundStyle(Theme.Palette.textSecondary)
                        }
                    }
                        // The app tint is white: a switch that is on would be white on white.
                        .tint(Theme.Palette.match)
                        .swipeActions {
                            // The app's white tint made a blank white square: a red bin on no background instead.
                            Button { pendingRemoval = url } label: {
                                Image(uiImage: UIImage(systemName: "trash")?
                                    .withTintColor(UIColor(Theme.Palette.danger), renderingMode: .alwaysOriginal) ?? UIImage())
                            }
                            .tint(.clear)
                            .accessibilityLabel("Supprimer")
                        }
                }
                if extensions.urls.isEmpty {
                    Text("Aucune extension sur votre compte pour l’instant.").foregroundStyle(Theme.Palette.textSecondary)
                }
                Button(isWorking ? "Enregistrement…" : "Ajouter une extension", systemImage: "plus") {
                    newURL = ""
                    addsExtension = true
                }
                .disabled(isWorking)
            } header: {
                Text("Vos extensions")
            } footer: {
                if let errorMessage {
                    Text(errorMessage).foregroundStyle(Theme.Palette.danger)
                } else {
                    Text("Collez l’adresse du manifest d’une extension. Glissez vers la gauche pour la retirer du compte. L’interrupteur l’active ou la masque pour ce profil.")
                }
            }
        }
        .alert("Ajouter une extension", isPresented: $addsExtension) {
            TextField("https://…/manifest.json", text: $newURL)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("Annuler", role: .cancel) {}
            Button("Ajouter") { change(newURL.trimmingCharacters(in: .whitespacesAndNewlines), adding: true) }
                .disabled(newURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        } message: {
            Text("Elle sera disponible sur tous les appareils du compte.")
        }
        .alert("Supprimer l’extension ?", isPresented: Binding(get: { pendingRemoval != nil }, set: { if !$0 { pendingRemoval = nil } })) {
            Button("Annuler", role: .cancel) {}
            Button("Supprimer", role: .destructive) {
                if let url = pendingRemoval { change(url, adding: false) }
            }
        } message: {
            Text("\(pendingRemoval.map(ExtensionStore.displayTitle) ?? "") sera retirée de tous les appareils du compte.")
        }
    }

    private func change(_ url: String, adding: Bool) {
        isWorking = true
        errorMessage = nil
        Task {
            do {
                try await syncEngine.changeExtension(url, adding: adding)
            } catch {
                errorMessage = error.localizedDescription
            }
            isWorking = false
        }
    }
}

// MARK: - À propos

private struct MobileAboutSettings: View {
    var body: some View {
        List {
            Section {
                LabeledContent("Version", value: "Plaid \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")")
                LabeledContent("Moteur vidéo", value: "libVLC (MobileVLCKit)")
                LabeledContent("Films et séries", value: "TMDB")
                LabeledContent("Disponibilité plateformes", value: "JustWatch (via TMDB)")
            } footer: {
                // TMDB API terms require their logo and this notice wherever its data is shown.
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    Image("TMDBLogo")
                        .resizable()
                        .scaledToFit()
                        .frame(height: Theme.Spacing.s)
                        .accessibilityLabel("TMDB")
                    Text("Ce produit utilise TMDB et les API de TMDB, sans être approuvé, certifié ni autrement validé par TMDB.")
                }
            }
        }
    }
}

/// The cast diagnostic, written only when the share sheet asks for it.
private struct CastDiagnosticFile: Transferable {
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .plainText) { _ in
            let system = ProcessInfo.processInfo.operatingSystemVersionString
            let header = "Plaid \(Report.currentAppVersion) · \(DeviceIdentity.hardwareIdentifier) · iOS \(system)"
            return SentTransferredFile(try CastDiagnostics.shared.write(header: header))
        }
    }
}
