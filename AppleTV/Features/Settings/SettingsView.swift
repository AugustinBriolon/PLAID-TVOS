import SwiftUI

/// Settings, laid out like the system Settings app: sections on the left, the focused section's
/// content on the right. Every section is reachable even when it holds nothing clickable
/// (a single scrolling page skipped those: the focus engine jumped over them).
struct SettingsView: View {
    @Environment(ExtensionStore.self) private var extensions
    @Environment(AuthService.self) private var auth
    @Environment(CloudSyncEngine.self) private var syncEngine
    @Environment(\.railBlocker) private var railBlocker
    @State private var preferences = AppPreferences.shared
    @State private var isShowingPairingSheet = false
    @State private var confirmsDeleteAccount = false
    @State private var confirmsSignOut = false
    @State private var deleteAccountError: String?
    @State private var isDeletingAccount = false
    @State private var showsPaywall = false
    @State private var section: SettingsSection = .account
    @FocusState private var focusedSection: SettingsSection?

    /// False while another tab is shown: the detail pane must stop blocking the rail.
    let isActive: Bool

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Spacing.xl) {
            sidebar
            // Recreate the pane on section change so scroll stays top-aligned with the sidebar:
            // a tall block above the first focusable made left-exit jump to the nav rail instead.
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                    Label(title(for: section), systemImage: section.symbol)
                        .font(Theme.Typography.rowTitle)
                        .foregroundStyle(Theme.Palette.textPrimary)
                    content(for: section)
                }
                .padding(Theme.Spacing.l)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.Palette.surface.opacity(0.5), in: RoundedRectangle(cornerRadius: Theme.Radius.panel, style: .continuous))
                .padding(.vertical, Theme.Spacing.xl)
                .id(section)
            }
            .scrollIndicators(.hidden)
            .focusSection()
        }
        .padding(.horizontal, Theme.Spacing.gutter)
        .background(Theme.Palette.canvas.ignoresSafeArea())
        #if DEBUG
        .onAppear {
            // Store-screenshot automation: open a section or the offers screen at launch (Debug builds only).
            let defaults = UserDefaults.standard
            if let name = defaults.string(forKey: "plaidDebugSection"),
               let target = SettingsSection.allCases.first(where: { "\($0)" == name }) {
                section = target
            }
            if defaults.bool(forKey: "plaidDebugPaywall") { showsPaywall = true }
            if defaults.bool(forKey: "plaidDebugSystemCaptions") { preferences.useSystemCaptions = true }
        }
        #endif
        .onChange(of: isActive, initial: true) { _, active in
            if !active { railBlocker.detailBlocksRail = false }
        }
        // Sidebar: rail reachable. Detail: block rail. Leaving sidebar for the rail must NOT block
        // (that disabled the icons mid-focus and trapped navigation on Accueil).
        .onChange(of: focusedSection) { old, new in
            if let new {
                railBlocker.detailBlocksRail = false
                if old == nil, new != section {
                    focusedSection = section
                } else {
                    section = new
                }
            } else if old != nil {
                Task { @MainActor in
                    await Task.yield()
                    guard isActive, focusedSection == nil, !railBlocker.railFocused else { return }
                    railBlocker.detailBlocksRail = true
                }
            }
        }
        .sheet(isPresented: $isShowingPairingSheet) {
            PairingModalSheet()
        }
        .confirmationDialog("Se déconnecter ?", isPresented: $confirmsSignOut, titleVisibility: .visible) {
            Button("Se déconnecter", role: .destructive, action: signOut)
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Les profils, Ma liste et la progression de cet appareil seront retirés. Ils restent sur votre compte.")
        }
        .confirmationDialog(
            "Supprimer le compte ?",
            isPresented: $confirmsDeleteAccount,
            titleVisibility: .visible
        ) {
            Button("Supprimer le compte", role: .destructive) {
                Task { await deleteAccount() }
            }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Profils, Ma liste, progression et appareils synchronisés seront effacés immédiatement. Cette action est définitive.")
        }
        .alert("Suppression impossible", isPresented: Binding(
            get: { deleteAccountError != nil },
            set: { if !$0 { deleteAccountError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(deleteAccountError ?? "")
        }
        .opensRailOnExit()
    }

    private func deleteAccount() async {
        isDeletingAccount = true
        defer { isDeletingAccount = false }
        do {
            try await auth.deleteAccount()
            // Account already gone remotely; wipe local foyer after credentials are cleared.
            syncEngine.clearLocalHousehold()
        } catch {
            deleteAccountError = error.localizedDescription
        }
    }

    private func signOut() {
        // Drop the token first so RootView's onChange(profiles) cannot push the wiped guest foyer.
        auth.logout()
        syncEngine.clearLocalHousehold()
    }

    /// Left column: one entry per section, like the system Settings app.
    private var sidebar: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text("Réglages")
                .font(Theme.Typography.pageTitle)
                .tracking(Theme.Typography.displayTracking)
                .foregroundStyle(Theme.Palette.textPrimary)
                .padding(.bottom, Theme.Spacing.m)
            ForEach(SettingsSection.allCases) { entry in
                Button { section = entry } label: {
                    Label(title(for: entry), systemImage: entry.symbol)
                        .font(Theme.Typography.cardTitle)
                        .foregroundStyle(Theme.Palette.textPrimary)
                        .lineLimit(1)
                        .padding(.horizontal, 22)
                        .padding(.vertical, 16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(SettingsRowButtonStyle(isSelected: entry == section))
                .focused($focusedSection, equals: entry)
                .accessibilityAddTraits(entry == section ? .isSelected : [])
            }
        }
        .frame(width: 560)
        .padding(.top, Theme.Spacing.xl)
        // The whole height of the page, not just the five entries: « left » from a setting lower than the last entry
        // still finds the list (nothing lay to the left at that height, and the rail opened instead).
        .frame(maxHeight: .infinity, alignment: .top)
        .focusSection()
    }

    private func title(for entry: SettingsSection) -> String {
        guard entry == .extensions, !extensions.urls.isEmpty else { return entry.title }
        return "\(entry.title) · \(extensions.urls.count)"
    }

    @ViewBuilder
    private func content(for entry: SettingsSection) -> some View {
        switch entry {
        case .account:
            cloudSyncContent
        case .metadata:
            VStack(spacing: Theme.Spacing.s) {
                languageMenuRow(
                    title: "Langue des métadonnées",
                    subtitle: "Titres, résumés et castings fournis par TMDB",
                    selectedCode: preferences.metadataLanguage
                ) { preferences.metadataLanguage = $0 }
                optionMenuRow(
                    title: "Masquer les spoilers",
                    subtitle: "Floute l'image des épisodes pas encore commencés : elle dévoile souvent l'intrigue",
                    options: [false, true], isSelected: { $0 == preferences.hideSpoilers }, label: \.onOffTitle
                ) { preferences.hideSpoilers = $0 }
                optionMenuRow(
                    title: "Griser les titres vus",
                    subtitle: "Les affiches des films et séries déjà vus s'effacent dans les rangées pour laisser ressortir le reste",
                    options: [false, true], isSelected: { $0 == preferences.dimSeenTitles }, label: \.onOffTitle
                ) { preferences.dimSeenTitles = $0 }
            }
        case .playback:
            VStack(spacing: Theme.Spacing.s) {
                languageMenuRow(
                    title: "Langue audio préférée",
                    subtitle: "Piste sonore sélectionnée par défaut lors du lancement d'une vidéo",
                    selectedCode: preferences.preferredAudioLanguage
                ) { preferences.preferredAudioLanguage = $0 }
                subtitleModeMenuRow
                if preferences.subtitleMode != .off {
                    languageMenuRow(
                        title: "Langue des sous-titres préférée",
                        subtitle: "Langue utilisée pour l'activation automatique des sous-titres",
                        selectedCode: preferences.preferredSubtitleLanguage
                    ) { preferences.preferredSubtitleLanguage = $0 }
                }
                systemCaptionsMenuRow
                if !preferences.useSystemCaptions {
                    subtitleSizeMenuRow
                    subtitleBackgroundMenuRow
                }
                SubtitlePreview(style: SystemCaptionStyle.resolved(preferences), screen: .television)
                upNextCountdownMenuRow
                frameRateMenuRow
                    .padding(.top, Theme.Spacing.xs)
            }
        case .extensions:
            extensionsContent
        case .about:
            aboutContent
        }
    }

    // MARK: - Section Compte & Synchronisation Cloud

    private var cloudSyncContent: some View {
        Group {
            if auth.isAuthenticated {
                VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                    accountIdentityRow
                    accountActionsRow
                    currentPlanSummary
                }
            } else {
                HStack(alignment: .center, spacing: Theme.Spacing.l) {
                    VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                        Text("Reliez toutes les Apple TV du foyer")
                            .font(Theme.Typography.cardTitle)
                            .foregroundStyle(.white)
                        Text("Partagez vos profils, votre historique « Reprendre », vos favoris et vos extensions entre vos différentes Apple TV. Les offres Pro et Ultra se gèrent avec un compte.")
                            .font(Theme.Typography.caption)
                            .foregroundStyle(Theme.Palette.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Button("Activer la synchronisation", systemImage: "link") {
                        isShowingPairingSheet = true
                    }
                    .buttonStyle(PillButtonStyle(kind: .primary))
                }
                .padding(.vertical, Theme.Spacing.xs)
            }
        }
    }

    private var accountIdentityRow: some View {
        HStack(alignment: .center, spacing: Theme.Spacing.m) {
            Image(systemName: "person.crop.circle.badge.checkmark")
                .font(.system(size: 40))
                .foregroundStyle(Color.green)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text(auth.accountEmail ?? "Compte connecté")
                    .font(Theme.Typography.cardTitle)
                    .foregroundStyle(.white)
                accountSyncStatus
            }
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private var accountSyncStatus: some View {
        if syncEngine.isSyncing {
            HStack(spacing: Theme.Spacing.s) {
                ProgressView()
                Text("Synchronisation en cours…")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Palette.info)
            }
        } else if let err = syncEngine.syncError {
            Text("Erreur : \(err)")
                .font(Theme.Typography.caption)
                .foregroundStyle(Theme.Palette.danger)
        } else if let notice = syncEngine.syncNotice {
            Text(notice)
                .font(Theme.Typography.caption)
                .foregroundStyle(Theme.Palette.textSecondary)
        } else if let date = syncEngine.lastSyncDate {
            Text("Dernière synchro : \(date.formatted(date: .abbreviated, time: .shortened))")
                .font(Theme.Typography.caption)
                .foregroundStyle(Theme.Palette.textSecondary)
        } else {
            Text("Synchronisation active sur le foyer")
                .font(Theme.Typography.caption)
                .foregroundStyle(Theme.Palette.textSecondary)
        }
    }

    private var accountActionsRow: some View {
        HStack(spacing: Theme.Spacing.s) {
            Button("Synchroniser", systemImage: "arrow.triangle.2.circlepath") {
                Task { await syncEngine.sync() }
            }
            .buttonStyle(PillButtonStyle(kind: .primary))
            .disabled(syncEngine.isSyncing)

            Button("Déconnexion", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) {
                confirmsSignOut = true
            }
            .buttonStyle(PillButtonStyle(kind: .secondary))
            // The audit script selects this button only under this identifier, which came with the confirmation.
            .accessibilityIdentifier("signOutAsksFirst")
            .disabled(isDeletingAccount)

            Button("Supprimer le compte", systemImage: "trash", role: .destructive) {
                confirmsDeleteAccount = true
            }
            .buttonStyle(PillButtonStyle(kind: .secondary))
            .disabled(isDeletingAccount)

            Spacer(minLength: 0)
        }
        // A full-width focus section, like the plan row below: "Gérer l'offre" sits at the far right, so from
        // "Synchroniser" nothing was straight below and "down" was refused (focus audit, ADR 0032).
        .focusSection()
    }

    private var currentPlanSummary: some View {
        HStack(spacing: Theme.Spacing.l) {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text("Offre \(planLabel(auth.plan))")
                    .font(Theme.Typography.cardTitle)
                    .foregroundStyle(Theme.Palette.textPrimary)
                Text(planSummary(auth.plan))
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
            }
            Spacer()
            Button(auth.plan == .ultra ? "Gérer l’offre" : "Voir les offres", systemImage: "sparkles") {
                showsPaywall = true
            }
            .buttonStyle(PillButtonStyle(kind: .primary))
        }
        .padding(.vertical, Theme.Spacing.s)
        .focusSection()
        .fullScreenCover(isPresented: $showsPaywall) {
            SubscriptionPaywallView()
        }
    }

    private func planLabel(_ plan: PlaidPlan) -> String {
        switch plan {
        case .free: "Free"
        case .pro: "Pro"
        case .ultra: "Ultra"
        }
    }

    private func planSummary(_ plan: PlaidPlan) -> String {
        let limits = PlanLimits.forPlan(plan)
        let sync = limits.cloudSync ? "sync cloud" : "local uniquement"
        return "\(limits.profilesLabel) · \(limits.appleDevicesLabel) · \(sync)"
    }

    /// Devices signed in to the account. Read-only here: they are signed out from the online account page.
    // MARK: - Sélecteurs de Langues (Menu natif tvOS avec options cachées)

    private func languageMenuRow(
        title: String,
        subtitle: String,
        selectedCode: String,
        onSelect: @escaping (String) -> Void
    ) -> some View {
        optionMenuRow(
            title: title, subtitle: subtitle, options: SupportedLanguage.all,
            isSelected: { $0.code == selectedCode }, label: \.name
        ) { onSelect($0.code) }
    }

    private var subtitleModeMenuRow: some View {
        optionMenuRow(
            title: "Activation des sous-titres", subtitle: subtitleModeDescription, options: SubtitlePreferenceMode.allCases,
            isSelected: { $0 == preferences.subtitleMode }, label: \.title
        ) { preferences.subtitleMode = $0 }
    }

    private var subtitleSizeMenuRow: some View {
        optionMenuRow(
            title: "Taille des sous-titres", subtitle: "Pour les sous-titres en texte, dès la prochaine lecture",
            options: SubtitleSize.allCases, isSelected: { $0 == preferences.subtitleSize }, label: \.title
        ) { preferences.subtitleSize = $0 }
    }

    private var systemCaptionsMenuRow: some View {
        optionMenuRow(
            title: "Style des sous-titres",
            subtitle: "Système : couleurs et taille choisies dans Réglages > Accessibilité > Sous-titres et sous-titrage",
            options: [false, true], isSelected: { $0 == preferences.useSystemCaptions }, label: \.captionStyleTitle
        ) { preferences.useSystemCaptions = $0 }
    }

    private var frameRateMenuRow: some View {
        optionMenuRow(
            title: "Adapter la fréquence d'image",
            subtitle: "Passe la TV au rythme du film (24 i/s…) pour un mouvement sans saccade. Nécessite « Adapter au contenu » dans Réglages > Vidéo et audio",
            options: [true, false], isSelected: { $0 == preferences.matchFrameRate }, label: \.onOffTitle
        ) { preferences.matchFrameRate = $0 }
    }

    private var upNextCountdownMenuRow: some View {
        optionMenuRow(
            title: "Épisode suivant automatique",
            subtitle: "Délai avant le lancement de l'épisode suivant pendant le générique. Désactivé, il ne part qu'à votre demande",
            options: UpNext.countdownChoices, isSelected: { $0 == preferences.upNextCountdown }, label: \.countdownTitle
        ) { preferences.upNextCountdown = $0 }
    }

    private var subtitleBackgroundMenuRow: some View {
        optionMenuRow(
            title: "Fond des sous-titres", subtitle: "Une bande sombre derrière le texte, pour les images claires",
            options: [false, true], isSelected: { $0 == preferences.subtitleBackground }, label: \.backgroundTitle
        ) { preferences.subtitleBackground = $0 }
    }

    /// A settings row that opens a menu of choices and shows the current one.
    private func optionMenuRow<Option: Hashable>(
        title: String,
        subtitle: String,
        options: [Option],
        isSelected: @escaping (Option) -> Bool,
        label: KeyPath<Option, String>,
        onSelect: @escaping (Option) -> Void
    ) -> some View {
        let current = options.first(where: isSelected).map { $0[keyPath: label] } ?? ""
        return Menu {
            ForEach(options, id: \.self) { option in
                Button {
                    onSelect(option)
                } label: {
                    if isSelected(option) {
                        Label(option[keyPath: label], systemImage: "checkmark")
                    } else {
                        Text(option[keyPath: label])
                    }
                }
            }
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(Theme.Typography.cardTitle)
                        .foregroundStyle(.white)
                    Text(subtitle)
                        .font(Theme.Typography.caption)
                        .foregroundStyle(Theme.Palette.textSecondary)
                }
                Spacer()
                HStack(spacing: 10) {
                    Text(current)
                        .font(Theme.Typography.cardTitle)
                        .foregroundStyle(Theme.Palette.info)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(Theme.Palette.textTertiary)
                }
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 16)
        }
        .buttonStyle(SettingsRowButtonStyle())
        .accessibilityLabel(title)
        .accessibilityValue(current)
        .accessibilityHint(subtitle)
    }

    private var subtitleModeDescription: String {
        switch preferences.subtitleMode {
        case .auto:
            return "Active les sous-titres complets si l'audio est étranger, ou forcés si l'audio est déjà dans votre langue."
        case .alwaysOn:
            return "Active systématiquement les sous-titres dans votre langue préférée, quel que soit l'audio."
        case .off:
            return "Désactive les sous-titres par défaut (activables manuellement pendant la lecture)."
        }
    }

    // MARK: - Section Extensions

    /// Read-only list (ADR 0027): extensions are added and removed from the account portal.
    private var extensionsContent: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.m) {
            Text("Ajoutez ou retirez vos extensions depuis votre espace compte sur \(auth.portalHost). Cette Apple TV les reçoit automatiquement ; ici, chaque profil peut les activer ou les masquer.")
                .font(Theme.Typography.caption)
                .foregroundStyle(Theme.Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            extensionSectionHeader("Incluse", detail: "Clic = on/off")
            extensionRow(
                title: "Disponibilité plateformes",
                subtitle: "Netflix, Disney+, Prime… sur la fiche (JustWatch)",
                isOn: preferences.showWatchProviders
            ) {
                preferences.showWatchProviders.toggle()
            }

            extensionSectionHeader(
                "Vos extensions",
                detail: "Clic = on/off pour ce profil"
            )

            ForEach(extensions.urls, id: \.self) { url in
                extensionRow(
                    title: ExtensionStore.displayTitle(url),
                    subtitle: ExtensionStore.maskedDisplay(url),
                    isOn: extensions.isEnabled(url)
                ) {
                    extensions.toggle(url)
                }
            }

            if extensions.urls.isEmpty {
                Text(auth.isAuthenticated
                     ? "Aucune extension sur votre compte pour l’instant."
                     : "Connectez cette Apple TV à un compte (section Compte) pour recevoir vos extensions.")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Palette.textTertiary)
            }
        }
    }

    private func extensionSectionHeader(_ title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(Theme.Typography.cardTitle)
                .foregroundStyle(Theme.Palette.textPrimary)
            Text(detail)
                .font(Theme.Typography.caption)
                .foregroundStyle(Theme.Palette.textTertiary)
        }
        .padding(.top, Theme.Spacing.s)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func extensionRow(
        title: String,
        subtitle: String,
        isOn: Bool,
        onToggle: @escaping () -> Void
    ) -> some View {
        Button(action: onToggle) {
            HStack(spacing: Theme.Spacing.m) {
                Image(systemName: isOn ? "checkmark.seal.fill" : "seal")
                    .font(Theme.Typography.cardTitle)
                    .foregroundStyle(isOn ? Color.green : Theme.Palette.textTertiary)
                    .frame(width: 36, alignment: .center)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(Theme.Typography.cardTitle)
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(Theme.Typography.caption)
                        .foregroundStyle(Theme.Palette.textSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Text(isOn ? "Activée" : "Masquée")
                    .font(Theme.Typography.cardTitle)
                    .foregroundStyle(isOn ? Theme.Palette.info : Theme.Palette.textTertiary)
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 16)
        }
        .buttonStyle(SettingsRowButtonStyle(scalesOnPress: false))
        .accessibilityLabel("\(title), \(isOn ? "activée" : "masquée")")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    // MARK: - Section À Propos

    private var aboutContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            aboutRow(label: "Version", value: "Plaid \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")")
            aboutRow(label: "Moteur vidéo", value: "libVLC (TVVLCKit)")
            aboutRow(label: "Films et séries", value: "TMDB")
            aboutRow(label: "Disponibilité plateformes", value: "JustWatch (via TMDB)")
            aboutRow(label: "Stockage partagé", value: "App Group Plaid")
            // TMDB API terms require their logo and this notice wherever its data is shown.
            Image("TMDBLogo")
                .resizable()
                .scaledToFit()
                .frame(height: Theme.Spacing.m)
                .padding(.top, Theme.Spacing.s)
                .accessibilityLabel("TMDB")
            Text("Ce produit utilise TMDB et les API de TMDB, sans être approuvé, certifié ni autrement validé par TMDB.")
                .font(Theme.Typography.caption)
                .foregroundStyle(Theme.Palette.textTertiary)
                .padding(.top, Theme.Spacing.s)
            supportRow
        }
    }

    /// Typing a long text with the remote is painful: the form opens on a phone (ADR 0055).
    private var supportRow: some View {
        let address = "\(auth.portalHost)/support"
        return HStack(alignment: .center, spacing: Theme.Spacing.l) {
            if let code = QRCode.image(from: "https://\(address)") {
                Image(uiImage: code)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 160, height: 160)
                    .padding(10)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: Theme.Radius.badge, style: .continuous))
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text("Un problème, une idée ?")
                    .font(Theme.Typography.cardTitle)
                    .foregroundStyle(.white)
                Text("Scannez ce code avec votre téléphone pour nous écrire, ou ouvrez \(address).")
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.top, Theme.Spacing.l)
        .accessibilityElement(children: .combine)
    }

    private func aboutRow(label: String, value: String) -> some View {
        HStack {
            Text(label)
                .font(Theme.Typography.caption)
                .foregroundStyle(Theme.Palette.textSecondary)
            Spacer()
            Text(value)
                .font(Theme.Typography.caption)
                .foregroundStyle(.white)
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Composants UI modulaires

private struct SettingsRowButtonStyle: ButtonStyle {
    /// The sidebar entry whose content is showing keeps a quiet highlight while focus is elsewhere.
    var isSelected = false
    /// Off for rows that use long-press: `isPressed` stays true on tvOS and leaves a stuck shrink.
    var scalesOnPress = true
    @Environment(\.isFocused) private var isFocused
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let pressed = scalesOnPress && configuration.isPressed
        return configuration.label
            .background {
                if isFocused {
                    RoundedRectangle(cornerRadius: Theme.Radius.button, style: .continuous)
                        .fill(Color.white.opacity(0.20))
                        .overlay {
                            RoundedRectangle(cornerRadius: Theme.Radius.button, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.35), lineWidth: 1.2)
                        }
                        .shadow(color: .black.opacity(0.35), radius: 8, y: 4)
                } else {
                    RoundedRectangle(cornerRadius: Theme.Radius.button, style: .continuous)
                        .fill(Color.white.opacity(isSelected ? 0.12 : 0.03))
                }
            }
            .scaleEffect(Theme.Motion.scale(focused: isFocused, pressed: pressed, focusScale: 1.02, reduceMotion: reduceMotion))
            .animation(Theme.Motion.focus, value: isFocused)
            .animation(Theme.Motion.press, value: pressed)
    }
}

private extension Bool {
    var onOffTitle: String { self ? "Activé" : "Désactivé" }

    /// Label of the subtitle style source choice.
    var captionStyleTitle: String { self ? "Système" : "Plaid" }

    /// Label of the subtitle background choice.
    var backgroundTitle: String { self ? "Avec fond" : "Sans fond" }
}
