import SwiftUI

/// « Lire sur… » (ADR 0060): Plaid on an Apple TV of the account, or a Chromecast. AirPlay is the player's own button.
struct MobileCastSheet: View {
    let controller: PlayerController
    @Environment(AuthService.self) private var auth
    @Environment(\.dismiss) private var dismiss
    @State private var chromecasts = ChromecastFinder.shared
    @State private var appleTVs: [CastTarget] = []
    @State private var sending: CastTarget.ID?
    @State private var message: String?
    @State private var searchedLongEnough = false

    var body: some View {
        NavigationStack {
            List {
                if !appleTVs.isEmpty {
                    Section {
                        ForEach(appleTVs) { target in
                            Button { send(to: target) } label: { appleTVRow(target) }
                                .disabled(sending != nil)
                        }
                    } header: {
                        Text("Plaid sur Apple TV")
                    } footer: {
                        Text(message ?? "Renommez vos Apple TV depuis votre espace compte.")
                    }
                }
                Section {
                    if controller.engine.isCasting {
                        Button("Revenir sur cet appareil", systemImage: "iphone") {
                            controller.engine.cast(to: nil)
                            dismiss()
                        }
                    }
                    ForEach(chromecasts.devices, id: \.name) { device in
                        Button {
                            controller.engine.cast(to: device)
                            dismiss()
                        } label: {
                            Label(device.name, systemImage: controller.engine.castName == device.name ? "checkmark" : "tv")
                        }
                    }
                    if chromecasts.devices.isEmpty {
                        Label("Recherche…", systemImage: "wifi").foregroundStyle(Theme.Palette.textSecondary)
                    }
                } header: {
                    Text("Chromecast")
                } footer: {
                    // The search never ends by itself: after a while, say what usually blocks it.
                    if chromecasts.devices.isEmpty, searchedLongEnough {
                        Text("Aucun Chromecast trouvé. Vérifiez qu’il est sur le même Wi-Fi que cet appareil et que Plaid a accès au réseau local (Réglages › Confidentialité › Réseau local). Pendant la lecture, gardez l’iPhone allumé dans Plaid.")
                    }
                }
                // No public API starts screen mirroring (ADR 0060): a TV that only speaks AirPlay needs these steps.
                Section {
                    Label("Ouvrez le Centre de contrôle, touchez Recopie de l’écran puis votre TV. Le film passe en plein écran sur la TV, l’iPhone garde les commandes.", systemImage: "rectangle.on.rectangle")
                        .foregroundStyle(Theme.Palette.textSecondary)
                } header: {
                    Text("TV AirPlay (Samsung, LG, Apple TV…)")
                }
            }
            .navigationTitle("Lire sur…")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("OK") { dismiss() } } }
            .task {
                chromecasts.start()
                appleTVs = await auth.castTargets()
            }
            .task {
                try? await Task.sleep(for: .seconds(8))
                searchedLongEnough = true
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func appleTVRow(_ target: CastTarget) -> some View {
        HStack {
            subtitled(target.name, target.isOpen ? target.model : "Plaid fermé", symbol: "appletv.fill")
            Spacer()
            if sending == target.id { ProgressView() }
        }
    }

    private func subtitled(_ title: String, _ caption: String?, symbol: String) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let caption {
                    Text(caption).font(.caption).foregroundStyle(Theme.Palette.textSecondary)
                }
            }
        } icon: {
            Image(systemName: symbol)
        }
    }

    /// The request waits up to 2 minutes on the server: an Apple TV where Plaid is closed starts as soon as it opens.
    private func send(to target: CastTarget) {
        guard let request = controller.castRequest else { return }
        sending = target.id
        message = nil
        controller.engine.pause()
        Task {
            defer { sending = nil }
            do {
                let id = try await auth.cast(request, to: target)
                for second in 0..<120 {
                    // An open Apple TV asks every 10 s: only after that is it worth saying to open Plaid.
                    if second == 12 || (second == 0 && !target.isOpen) {
                        message = "Ouvrez Plaid sur « \(target.name) » : la lecture y démarrera."
                    }
                    try await Task.sleep(for: .seconds(1))
                    let status = await auth.castStatus(id)
                    if status == "playing" {
                        dismiss()
                        controller.close()
                        return
                    }
                    if status == "expired" { break }
                }
                message = "« \(target.name) » n'a pas répondu."
                controller.engine.play()
            } catch is CancellationError {
            } catch {
                message = error.localizedDescription
                controller.engine.play()
            }
        }
    }
}

