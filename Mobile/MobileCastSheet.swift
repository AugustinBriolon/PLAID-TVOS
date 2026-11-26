import AVKit
import SwiftUI

/// « Lire sur… » (ADR 0060): Plaid on an Apple TV of the account, AirPlay to any Apple TV, or a Chromecast.
struct MobileCastSheet: View {
    let controller: PlayerController
    @Environment(AuthService.self) private var auth
    @Environment(\.dismiss) private var dismiss
    @State private var chromecasts = ChromecastFinder.shared
    @State private var externalDisplay = ExternalDisplay.shared
    @State private var appleTVs: [CastTarget] = []
    @State private var sending: CastTarget.ID?
    @State private var message: String?
    @State private var airPlayPicker = AirPlayPicker()

    private var airPlayCaption: String? {
        if externalDisplay.isActive { return "Image et son" }
        return externalDisplay.soundName == nil ? nil : "Son seulement"
    }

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
                    Button { airPlayPicker.open() } label: {
                        subtitled(externalDisplay.screenName ?? externalDisplay.soundName ?? "AirPlay",
                                  airPlayCaption, symbol: "airplayvideo")
                    }
                    .background(AirPlayPickerHost(picker: airPlayPicker))
                } header: {
                    Text("AirPlay")
                } footer: {
                    if externalDisplay.soundName != nil, !externalDisplay.isActive {
                        Text("Pour l'image : Centre de contrôle → Recopie de l'écran.")
                    }
                }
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
            }
            .navigationTitle("Lire sur…")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("OK") { dismiss() } } }
            .task {
                chromecasts.start()
                appleTVs = await auth.castTargets()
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
                    if second == 8 || (second == 0 && !target.isOpen) {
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

/// The system AirPlay menu, opened from a row of the sheet rather than from its own small icon.
@MainActor
final class AirPlayPicker {
    let view: AVRoutePickerView = {
        let view = AVRoutePickerView()
        view.prioritizesVideoDevices = true
        return view
    }()

    func open() {
        // AVRoutePickerView has no API to open its menu: its inner button does.
        view.subviews.compactMap { $0 as? UIButton }.first?.sendActions(for: .touchUpInside)
    }
}

private struct AirPlayPickerHost: UIViewRepresentable {
    let picker: AirPlayPicker
    func makeUIView(context: Context) -> AVRoutePickerView {
        picker.view.alpha = 0.011 // in the hierarchy so its menu can open, never seen
        return picker.view
    }
    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}
