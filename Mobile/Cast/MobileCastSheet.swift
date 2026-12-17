import MobileVLCKit
import SwiftUI

/// « Lire sur » (ADR 0060): this iPhone, the account's Apple TVs on this Wi-Fi, Chromecast TVs, and Cast speakers that
/// only take the sound. Devices only: AirPlay keeps its own system button in the player.
struct MobileCastSheet: View {
    let controller: PlayerController
    @Environment(AuthService.self) private var auth
    @Environment(\.dismiss) private var dismiss
    @State private var chromecasts = ChromecastFinder.shared
    @State private var appleTVs = AppleTVFinder.shared
    @State private var accountScreens: [CastTarget] = []
    @State private var sending: CastTarget.ID?
    /// One short line under the screen it concerns: « Ouvrez Plaid », « N'a pas répondu »…
    @State private var notes: [CastTarget.ID: String] = [:]
    @State private var isSearching = true
    /// A TV that cannot show this source, with the source of the film it can show, if any: asked before sending.
    @State private var refusal: Refusal?
    @State private var lookingUp: VLCRendererItem?

    struct Refusal: Identifiable {
        let device: VLCRendererItem
        let name: String
        let limits: String
        let alternative: StreamItem?
        /// The TV surely cannot show the source; false: it may not (its model does not tell), and a source it
        /// surely shows exists.
        let certain: Bool
        var id: ObjectIdentifier { ObjectIdentifier(device) }
    }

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
                    Section {
                        ForEach(plaidScreens) { screen in
                            deviceRow(screen.name, symbol: "appletv", note: notes[screen.id] ?? (screen.isOpen ? nil : "Plaid fermé"),
                                      isSending: sending == screen.id) { send(to: screen) }
                                .disabled(sending != nil)
                        }
                        ForEach(televisions, id: \.self) { chromecast($0, symbol: "tv") }
                    } header: {
                        Text("Téléviseurs")
                    } footer: {
                        if let media, !media.label.isEmpty { Text("Cette source : \(media.label)") }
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
                appleTVs.start()
                accountScreens = await auth.castTargets()
            }
            .task {
                // Discovery never says it is done: a few seconds is when the devices on the Wi-Fi have answered.
                try? await Task.sleep(for: .seconds(6))
                isSearching = false
            }
        }
        // A modal, the same on every iOS: a confirmation dialog is an action sheet on iOS 18 and an arrow popover
        // from iOS 26.
        .sheet(item: $refusal) { refusal in
            CastRefusalSheet(name: refusal.name, limits: refusal.limits, format: media?.label ?? "", alternative: refusal.alternative,
                             certain: refusal.certain, onSwitch: { alternative in
                controller.switchSource(to: alternative, thenCastTo: refusal.device)
                dismiss()
            }, onTry: { send(refusal.device) })
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var plaidScreens: [CastTarget] { CastTarget.inReach(accountScreens, nearbyModels: appleTVs.models) }
    /// Cast devices that show the picture; the others (a hi-fi receiver) only play the sound.
    private var televisions: [VLCRendererItem] { chromecasts.devices.filter(Self.showsPicture) }
    private var speakers: [VLCRendererItem] { chromecasts.devices.filter { !Self.showsPicture($0) } }

    private static func showsPicture(_ device: VLCRendererItem) -> Bool {
        device.flags & Int32(VLCRendererPlay.playsVideo.rawValue) != 0
    }

    /// The picture to send, as libVLC read it, else as the source's name says.
    private var media: CastMedia? {
        controller.engine.castMedia ?? controller.currentStream.map { CastMedia(release: $0.release) }
    }

    private func chromecast(_ device: VLCRendererItem, symbol: String) -> some View {
        let note = symbol == "tv" ? media.map { chromecasts.profile(for: device).note(for: $0) } : nil
        return deviceRow(chromecasts.label(for: device), symbol: symbol, verdict: note, isCurrent: controller.engine.castRenderer === device,
                         isSending: lookingUp === device) {
            // A source it may not show is sent at once when no other would surely do better; else the viewer picks.
            guard let verdict = note?.verdict, verdict != .plays else { return send(device) }
            lookingUp = device
            Task {
                let profile = chromecasts.profile(for: device)
                let alternative = await controller.compatibleSource(for: profile)
                lookingUp = nil
                guard CastDeviceProfile.asks(verdict, hasAlternative: alternative != nil) else { return send(device) }
                refusal = Refusal(device: device, name: chromecasts.label(for: device), limits: profile.limits,
                                  alternative: alternative, certain: verdict == .cannot)
            }
        }
    }

    private func send(_ device: VLCRendererItem) {
        controller.engine.cast(to: device)
        dismiss()
    }

    private func deviceRow(_ name: String, symbol: String, note: String? = nil, verdict: (text: String, verdict: CastVerdict)? = nil,
                           isCurrent: Bool = false, isSending: Bool = false, action: @escaping () -> Void) -> some View {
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
                    if let verdict {
                        // An icon as well as a color: the verdict reads without color too.
                        Text("\(Image(systemName: verdict.verdict.symbol)) \(verdict.text)")
                            .font(.caption)
                            .foregroundStyle(verdict.verdict.ink)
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
                let sent = Date()
                var pickedUp: Date?
                // An open Apple TV asks every 10 s: only after that is it worth saying to open Plaid.
                if !screen.isOpen { notes[screen.id] = "Ouvrez Plaid sur cette TV" }
                while true {
                    try await Task.sleep(for: .seconds(1))
                    let status = await auth.castStatus(id)
                    if pickedUp == nil, status.status == "playing" {
                        pickedUp = Date()
                        notes[screen.id] = "Lancement sur la TV…"
                    } else if pickedUp == nil, Date().timeIntervalSince(sent) >= 12 {
                        notes[screen.id] = "Ouvrez Plaid sur cette TV"
                    }
                    // The phone keeps its player until the TV really plays (ADR 0084): a failure there resumes here.
                    switch CastFollowUp.next(status, waited: Date().timeIntervalSince(sent),
                                             sincePickUp: pickedUp.map { Date().timeIntervalSince($0) }) {
                    case .keepWaiting:
                        continue
                    case .handedOver:
                        dismiss()
                        controller.close()
                        return
                    case .failed(let message):
                        notes[screen.id] = "La TV n’a pas pu lire : \(message)"
                    case .noAnswer:
                        notes[screen.id] = "N’a pas répondu"
                    }
                    break
                }
                controller.engine.play()
            } catch is CancellationError {
            } catch {
                notes[screen.id] = error.localizedDescription
                controller.engine.play()
            }
        }
    }
}

extension CastVerdict {
    var symbol: String {
        switch self {
        case .plays: "checkmark.circle"
        case .mayPlay: "questionmark.circle"
        case .cannot: "xmark.circle"
        }
    }

    var ink: Color {
        switch self {
        case .plays: Theme.Palette.match
        case .mayPlay: Theme.Palette.rating
        case .cannot: Theme.Palette.danger
        }
    }
}

/// Asked before sending to a TV that cannot (or may not) show the source playing: what it cannot show, what it
/// surely shows, and the way out: the best source of the film it surely shows, when there is one; send anyway; close.
/// Nothing is blocked. Used for a Chromecast (« Lire sur ») and for an AirPlay screen (the player's AirPlay button).
struct CastRefusalSheet: View {
    let name: String
    let limits: String
    let format: String
    let alternative: StreamItem?
    /// False: the TV may not show it (its model does not tell); the words say « peut-être ».
    var certain = true
    let onSwitch: (StreamItem) -> Void
    let onTry: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var textHeight: CGFloat = 220
    @State private var actionsHeight: CGFloat = 140

    var body: some View {
        // The words scroll once they outgrow the screen (largest text sizes); the actions stay in reach below.
        // Each part is measured at its natural height, so the detent never feeds back into what it measures.
        ScrollView {
            message
                .padding([.horizontal, .top], Theme.Spacing.l)
                .onGeometryChange(for: CGFloat.self) { $0.size.height.rounded() } action: { if abs($0 - textHeight) > 1 { textHeight = $0 } }
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom) {
            actions
                .padding(Theme.Spacing.l)
                .background(Theme.Palette.canvas)
                .onGeometryChange(for: CGFloat.self) { $0.size.height.rounded() } action: { if abs($0 - actionsHeight) > 1 { actionsHeight = $0 } }
        }
        .presentationDetents([.height(textHeight + actionsHeight + Theme.Spacing.s), .large])
        .presentationDragIndicator(.visible)
        // Opaque: over the moving picture a see-through sheet left the words hard to read.
        .presentationBackground(Theme.Palette.canvas)
    }

    private var message: some View {
        VStack(spacing: Theme.Spacing.s) {
            Image(systemName: certain ? "tv.slash" : "questionmark.circle")
                .font(.largeTitle)
                .foregroundStyle(certain ? Theme.Palette.danger : Theme.Palette.rating)
                .accessibilityHidden(true)
            Text(certain ? "« \(name) » ne peut pas lire cette source" : "« \(name) » ne lit peut-être pas cette source")
                .font(.title3.weight(.semibold))
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            Text(explanation)
                .font(.subheadline)
                .foregroundStyle(Theme.Palette.textSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
    }

    private var actions: some View {
        VStack(spacing: Theme.Spacing.s) {
            if let alternative {
                let target = CastMedia(release: alternative.release).label
                Button {
                    dismiss()
                    onSwitch(alternative)
                } label: {
                    Text(target.isEmpty ? "Passer à une source compatible" : "Passer en \(target) et envoyer")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.Palette.textPrimary)
                .foregroundStyle(Theme.Palette.canvas)
            }
            Button {
                dismiss()
                onTry()
            } label: {
                Text("Envoyer quand même").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            Button("Fermer", role: .cancel) { dismiss() }
                .foregroundStyle(Theme.Palette.textSecondary)
        }
        .controlSize(.large)
    }

    private var explanation: String {
        let source = format.isEmpty ? "Cette source" : "Cette source est en \(format)"
        let way = alternative == nil
            ? " Aucune source de ce film ne passe à coup sûr sur cette TV : vous pouvez l'envoyer quand même."
            : " Une autre source du même film passe à coup sûr, au même moment du film."
        return "\(source) ; cette TV lit à coup sûr \(limits).\(way)"
    }
}

extension View {
    /// Debug builds only: `PLAID_DEBUG_CAST_REFUSAL=switch|none` shows the question asked before sending to a TV that
    /// cannot show the source, over a black screen, with or without a source to switch to.
    @ViewBuilder
    func debugCastRefusal() -> some View {
        #if DEBUG
        if let kind = ProcessInfo.processInfo.environment["PLAID_DEBUG_CAST_REFUSAL"] {
            Color.black.ignoresSafeArea().sheet(isPresented: .constant(true)) {
                CastRefusalSheet(name: "Chambre", limits: "jusqu'au 1080p, en H.264", format: "4K HEVC",
                                 alternative: kind == "switch" ? StreamItem(name: "X\n1080p", description: "Film.2024.1080p.x264", url: "https://example.invalid/1") : nil,
                                 onSwitch: { _ in }, onTry: {})
            }
        } else {
            self
        }
        #else
        self
        #endif
    }
}
