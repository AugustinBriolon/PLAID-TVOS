import SwiftUI

/// « Lire sur… » (ADR 0060): hands what is playing to Plaid on an Apple TV of the account, at the same second, with
/// the same source and tracks. AirPlay and Chromecast are not offered: they cannot play the extensions' Matroska files.
struct MobileCastSheet: View {
    let controller: PlayerController
    @Environment(AuthService.self) private var auth
    @Environment(\.dismiss) private var dismiss
    @State private var targets: [CastTarget]?
    @State private var sending: CastTarget.ID?
    @State private var message: String?

    var body: some View {
        NavigationStack {
            List {
                if let targets {
                    if targets.isEmpty {
                        Section {
                            Text("Aucune Apple TV avec Plaid sur ce compte. Installez Plaid sur l’Apple TV et connectez-la au même compte.")
                                .foregroundStyle(Theme.Palette.textSecondary)
                        }
                    } else {
                        Section {
                            ForEach(targets) { target in
                                Button { send(to: target) } label: { row(target) }
                                    .disabled(sending != nil)
                            }
                        } footer: {
                            Text("La lecture reprend sur l’Apple TV au même endroit, avec la même source, le même son et les mêmes sous-titres. Plaid doit y être ouvert.")
                        }
                    }
                } else {
                    Section { ProgressView().frame(maxWidth: .infinity) }
                }
                if let message {
                    Section { Text(message) }
                }
                Section {} footer: {
                    Text("AirPlay et Chromecast ne savent pas lire les fichiers MKV que renvoient vos extensions : Plaid confie la lecture à son app sur l’Apple TV.")
                }
            }
            .navigationTitle("Lire sur…")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } } }
            .task { targets = await auth.castTargets() }
        }
        .presentationDetents([.medium, .large])
    }

    private func row(_ target: CastTarget) -> some View {
        HStack(spacing: Theme.Spacing.s) {
            Image(systemName: "appletv.fill").frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(target.name).foregroundStyle(Theme.Palette.textPrimary)
                Text(target.isAwake ? "Plaid ouvert" : "Ouvrez Plaid sur cette Apple TV")
                    .font(.caption).foregroundStyle(Theme.Palette.textSecondary)
            }
            Spacer()
            if sending == target.id { ProgressView() }
        }
    }

    private func send(to target: CastTarget) {
        guard let request = controller.castRequest else {
            message = "La lecture n’a pas encore démarré : réessayez dans un instant."
            return
        }
        sending = target.id
        message = nil
        controller.engine.pause()
        Task {
            defer { sending = nil }
            do {
                let id = try await auth.cast(request, to: target)
                // The Apple TV asks every 5 seconds while Plaid is open.
                for _ in 0..<8 {
                    try? await Task.sleep(for: .seconds(1))
                    if await auth.castStatus(id) == "playing" {
                        dismiss()
                        controller.close()
                        return
                    }
                }
                message = "Ouvrez Plaid sur « \(target.name) » : la lecture y démarrera dans les 2 minutes."
            } catch {
                message = error.localizedDescription
                controller.engine.play()
            }
        }
    }
}
