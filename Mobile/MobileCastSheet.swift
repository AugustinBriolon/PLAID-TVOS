import MobileVLCKit
import SwiftUI

/// « Lire sur » (ADR 0060): this iPhone, the account's Apple TVs running Plaid, Chromecast TVs, and Cast speakers that
/// only take the sound. Devices only: AirPlay keeps its own system button in the player.
struct MobileCastSheet: View {
    let controller: PlayerController
    @Environment(AuthService.self) private var auth
    @Environment(\.dismiss) private var dismiss
    @State private var chromecasts = ChromecastFinder.shared
    @State private var plaidScreens: [CastTarget] = []
    @State private var sending: CastTarget.ID?
    /// One short line under the screen it concerns: « Ouvrez Plaid », « N'a pas répondu »…
    @State private var notes: [CastTarget.ID: String] = [:]
    @State private var isSearching = true

    var body: some View {
        NavigationStack {
            List {
                Section {
                    deviceRow("Cet iPhone", symbol: "iphone", isCurrent: !controller.engine.isCasting) {
                        if controller.engine.isCasting { controller.engine.cast(to: nil) }
                        dismiss()
                    }
                }
                if !plaidScreens.isEmpty || !televisions.isEmpty {
                    Section("Téléviseurs") {
                        ForEach(plaidScreens) { screen in
                            deviceRow(screen.name, symbol: "appletv", note: notes[screen.id] ?? (screen.isOpen ? nil : "Plaid fermé"),
                                      isSending: sending == screen.id) { send(to: screen) }
                                .disabled(sending != nil)
                        }
                        ForEach(televisions, id: \.self) { chromecast($0, symbol: "tv") }
                    }
                }
                if !speakers.isEmpty {
                    Section("Enceintes") {
                        ForEach(speakers, id: \.self) { chromecast($0, symbol: "hifispeaker") }
                    }
                }
                if !isSearching, plaidScreens.isEmpty, chromecasts.devices.isEmpty {
                    Text("Aucun appareil trouvé").foregroundStyle(Theme.Palette.textSecondary)
                }
            }
            .navigationTitle("Lire sur")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if isSearching { ToolbarItem(placement: .topBarTrailing) { ProgressView() } }
            }
            .task {
                chromecasts.start()
                plaidScreens = await auth.castTargets()
            }
            .task {
                // Discovery never says it is done: a few seconds is when the devices on the Wi-Fi have answered.
                try? await Task.sleep(for: .seconds(6))
                isSearching = false
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    /// Cast devices that show the picture; the others (a hi-fi receiver) only play the sound.
    private var televisions: [VLCRendererItem] { chromecasts.devices.filter(Self.showsPicture) }
    private var speakers: [VLCRendererItem] { chromecasts.devices.filter { !Self.showsPicture($0) } }

    private static func showsPicture(_ device: VLCRendererItem) -> Bool {
        device.flags & Int32(VLCRendererPlay.playsVideo.rawValue) != 0
    }

    private func chromecast(_ device: VLCRendererItem, symbol: String) -> some View {
        deviceRow(chromecasts.label(for: device), symbol: symbol, isCurrent: controller.engine.castRenderer === device) {
            controller.engine.cast(to: device)
            dismiss()
        }
    }

    private func deviceRow(_ name: String, symbol: String, note: String? = nil, isCurrent: Bool = false,
                           isSending: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Theme.Spacing.s) {
                Image(systemName: symbol)
                    .font(.body.weight(.medium))
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).foregroundStyle(Theme.Palette.textPrimary)
                    if let note {
                        Text(note).font(.caption).foregroundStyle(Theme.Palette.textSecondary)
                    }
                }
                Spacer(minLength: 0)
                if isSending {
                    ProgressView()
                } else if isCurrent {
                    Image(systemName: "checkmark").font(.body.weight(.semibold))
                }
            }
            .contentShape(Rectangle())
        }
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }

    /// The request waits up to 2 minutes on the server: an Apple TV where Plaid is closed starts as soon as it opens.
    private func send(to screen: CastTarget) {
        guard let request = controller.castRequest else { return }
        sending = screen.id
        notes[screen.id] = nil
        controller.engine.pause()
        Task {
            defer { sending = nil }
            do {
                let id = try await auth.cast(request, to: screen)
                for second in 0..<120 {
                    // An open Apple TV asks every 10 s: only after that is it worth saying to open Plaid.
                    if second == 12 || (second == 0 && !screen.isOpen) { notes[screen.id] = "Ouvrez Plaid sur cette TV" }
                    try await Task.sleep(for: .seconds(1))
                    let status = await auth.castStatus(id)
                    if status == "playing" {
                        dismiss()
                        controller.close()
                        return
                    }
                    if status == "expired" { break }
                }
                notes[screen.id] = "N’a pas répondu"
                controller.engine.play()
            } catch is CancellationError {
            } catch {
                notes[screen.id] = error.localizedDescription
                controller.engine.play()
            }
        }
    }
}
