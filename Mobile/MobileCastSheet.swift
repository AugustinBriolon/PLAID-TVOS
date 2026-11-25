import SwiftUI

/// « Lire sur… » (ADR 0060): a Chromecast on the Wi-Fi, or Plaid on an Apple TV of the account.
struct MobileCastSheet: View {
    let controller: PlayerController
    @Environment(AuthService.self) private var auth
    @Environment(\.dismiss) private var dismiss
    @State private var chromecasts = ChromecastFinder.shared
    @State private var appleTVs: [CastTarget] = []
    @State private var sending: CastTarget.ID?
    @State private var message: String?

    var body: some View {
        NavigationStack {
            List {
                Section("Chromecast") {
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
                }
                if !appleTVs.isEmpty {
                    Section {
                        ForEach(appleTVs) { target in
                            Button { send(to: target) } label: {
                                HStack {
                                    Label {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(target.name)
                                            if let model = target.model {
                                                Text(model).font(.caption).foregroundStyle(Theme.Palette.textSecondary)
                                            }
                                        }
                                    } icon: {
                                        Image(systemName: "appletv.fill")
                                    }
                                    Spacer()
                                    if sending == target.id { ProgressView() }
                                }
                            }
                            .disabled(sending != nil)
                        }
                    } header: {
                        Text("Apple TV")
                    } footer: {
                        Text(message ?? "Renommez vos Apple TV depuis votre espace compte.")
                    }
                }
            }
            .navigationTitle("Lire sur…")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("OK") { dismiss() } } }
            .task {
                chromecasts.start()
                appleTVs = await auth.castTargets()
            }
        }
        .presentationDetents([.medium])
    }

    private func send(to target: CastTarget) {
        guard let request = controller.castRequest else { return }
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
                message = "Ouvrez Plaid sur « \(target.name) »."
            } catch {
                message = error.localizedDescription
                controller.engine.play()
            }
        }
    }
}
