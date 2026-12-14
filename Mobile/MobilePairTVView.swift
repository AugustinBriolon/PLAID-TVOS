import AVFoundation
import SwiftUI
import VisionKit

/// Réglages › « Connecter une Apple TV »: type or scan the code the TV shows, see which screen asks, then approve
/// or refuse (ADR 0098). The rules live in `PairTVModel`.
struct MobilePairTVView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var model: PairTVModel
    @State private var showsScanner = false
    @State private var cameraRefused = false
    @FocusState private var codeFocused: Bool
    private let auth: AuthService

    init(auth: AuthService) {
        _model = State(initialValue: PairTVModel(service: auth, portalHost: auth.portalHost))
        self.auth = auth
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Theme.Spacing.l) {
                    switch model.phase {
                    case .entry, .looking: entry
                    case .confirming(let name), .answering(let name): confirmation(name)
                    case .approved(let name): outcome(
                        symbol: "checkmark.circle.fill", tint: .green, title: "« \(name) » se connecte",
                        detail: "Vos profils, Ma liste et votre progression arrivent sur l'écran dans quelques secondes."
                    )
                    case .refused(let name): outcome(
                        symbol: "xmark.circle.fill", tint: Theme.Palette.textSecondary, title: "Connexion refusée",
                        detail: "« \(name) » n'a pas accès à votre compte."
                    )
                    }
                }
                .padding(Theme.Spacing.l)
                .frame(maxWidth: 480)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.Palette.canvas)
            .foregroundStyle(Theme.Palette.textPrimary)
            .navigationTitle("Connecter une Apple TV")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } }
            }
            .animation(.snappy, value: model.phase)
            .sensoryFeedback(trigger: model.phase) { _, phase in
                switch phase {
                case .confirming: .selection
                case .approved: .success
                case .refused: .warning
                default: nil
                }
            }
            .sensoryFeedback(.error, trigger: model.failure) { _, failure in failure != nil }
            .onChange(of: model.phase, initial: true) { _, phase in codeFocused = phase == .entry }
            .sheet(isPresented: $showsScanner) { scanner }
            // The device list says whether approving pushes a device out of the plan's limit.
            .task { await auth.refreshDevices() }
        }
    }

    // MARK: - Code entry

    private var entry: some View {
        VStack(spacing: Theme.Spacing.l) {
            Image(systemName: "appletv")
                .font(.system(size: 56))
                .foregroundStyle(Theme.Palette.textSecondary)
                .accessibilityHidden(true)
            Text("Sur l'Apple TV, choisissez « Se connecter ». Saisissez ici les 4 chiffres affichés à l'écran.")
                .font(.callout)
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.Palette.textSecondary)

            HStack(spacing: Theme.Spacing.xs) {
                Text("PLAID-").foregroundStyle(Theme.Palette.textSecondary)
                TextField("0000", text: $model.digits)
                    .keyboardType(.numberPad)
                    .focused($codeFocused)
                    .frame(width: 110)
                    .disabled(model.phase != .entry)
                    .accessibilityLabel("Code de jumelage, 4 chiffres")
                if model.phase == .looking { ProgressView() }
            }
            .font(.system(.largeTitle, design: .monospaced).weight(.bold))
            .padding(.horizontal, Theme.Spacing.l)
            .padding(.vertical, Theme.Spacing.m)
            .background(Theme.Palette.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))

            if let failure = model.failure {
                notice(failure.message)
            } else if cameraRefused {
                notice("Plaid n'a pas accès à l'appareil photo. Saisissez le code, ou autorisez l'appareil photo dans Réglages › Apps › Plaid.")
            }

            if DataScannerViewController.isSupported {
                Button("Scanner le QR code", systemImage: "qrcode.viewfinder") {
                    Task {
                        cameraRefused = !(await AVCaptureDevice.requestAccess(for: .video))
                        showsScanner = !cameraRefused
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .disabled(model.phase != .entry)
            }
        }
    }

    private func notice(_ text: String) -> some View {
        Label(text, systemImage: "exclamationmark.circle.fill")
            .font(.footnote)
            .foregroundStyle(Theme.Palette.danger)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var scanner: some View {
        QRScanner { payload in
            Task { if await model.scanned(payload) { showsScanner = false } }
        }
        .ignoresSafeArea()
        .overlay(alignment: .top) {
            HStack {
                Text("Visez le QR code affiché sur l'Apple TV").font(.callout.weight(.semibold))
                Spacer()
                Button("Annuler") { showsScanner = false }
            }
            .padding(Theme.Spacing.m)
            .background(.regularMaterial)
        }
    }

    // MARK: - Approve or refuse

    private func confirmation(_ name: String) -> some View {
        let isAnswering = model.phase == .answering(deviceName: name)
        return VStack(spacing: Theme.Spacing.l) {
            Image(systemName: "appletv.fill")
                .font(.system(size: 56))
                .accessibilityHidden(true)
            VStack(spacing: Theme.Spacing.xs) {
                Text("« \(name) »").font(.title.weight(.bold))
                Text("demande à se connecter au compte")
                    .foregroundStyle(Theme.Palette.textSecondary)
                Text(auth.accountEmail ?? "").font(.headline)
            }
            .multilineTextAlignment(.center)
            Text("Approuvez seulement si ce code est affiché sur votre propre écran : l'appareil aura accès à vos profils et à vos extensions.")
                .font(.footnote)
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.Palette.textSecondary)
            if let warning = PairingApproval.signedOutWarning(
                PairingApproval.signedOutByApproval(devices: auth.devices, limit: auth.limits.maxAppleDevices),
                limit: auth.limits.maxAppleDevices
            ) {
                Label(warning, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote.weight(.semibold))
                    .padding(Theme.Spacing.s)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.Palette.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.button, style: .continuous))
            }
            VStack(spacing: Theme.Spacing.s) {
                Button {
                    Task { await model.approve() }
                } label: {
                    Group {
                        if isAnswering { ProgressView() } else { Text("Approuver").fontWeight(.semibold) }
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.Palette.accent)
                Button {
                    Task { await model.refuse() }
                } label: {
                    Text("Refuser").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
            .controlSize(.large)
            .disabled(isAnswering)
        }
    }

    private func outcome(symbol: String, tint: Color, title: String, detail: String) -> some View {
        VStack(spacing: Theme.Spacing.l) {
            Image(systemName: symbol)
                .font(.system(size: 64))
                .foregroundStyle(tint)
                .symbolEffect(.bounce, value: model.phase)
                .accessibilityHidden(true)
            VStack(spacing: Theme.Spacing.xs) {
                Text(title).font(.title2.weight(.bold))
                Text(detail).foregroundStyle(Theme.Palette.textSecondary)
            }
            .multilineTextAlignment(.center)
            VStack(spacing: Theme.Spacing.s) {
                Button {
                    dismiss()
                } label: {
                    Text("OK").fontWeight(.semibold).foregroundStyle(.white).frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.Palette.accent)
                Button("Connecter un autre écran") { model.startOver() }
            }
            .controlSize(.large)
        }
    }
}

/// The system's live QR reader. It only hands the text of what it reads to `onRead`; nothing is opened or stored.
private struct QRScanner: UIViewControllerRepresentable {
    let onRead: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onRead: onRead) }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.qr])], isHighlightingEnabled: true)
        scanner.delegate = context.coordinator
        try? scanner.startScanning()
        return scanner
    }

    func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {}

    static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: Coordinator) {
        scanner.stopScanning()
    }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onRead: (String) -> Void
        init(onRead: @escaping (String) -> Void) { self.onRead = onRead }

        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            for case .barcode(let code) in addedItems {
                if let payload = code.payloadStringValue { onRead(payload) }
            }
        }
    }
}
