import SwiftUI

/// Opened from a title page with no extension to play it (ADR 0092). The Apple TV never adds an extension itself
/// (ADR 0027): a paired TV shows a QR code to the portal's Extensions page, an unpaired one the pairing sheet.
struct AddExtensionSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AuthService.self) private var auth

    var body: some View {
        if auth.isAuthenticated {
            portalCode
        } else {
            PairingModalSheet()
        }
    }

    private var portalCode: some View {
        let address = "\(auth.portalHost)/#extensions"
        return ZStack {
            Theme.Palette.canvas.ignoresSafeArea()
            HStack(alignment: .center, spacing: 60) {
                if let code = QRCode.image(from: "https://\(address)") {
                    Image(uiImage: code)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 260, height: 260)
                        .padding(14)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: Theme.Radius.panel, style: .continuous))
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                    Text("Ajouter une extension")
                        .font(Theme.Typography.pageTitle)
                        .foregroundStyle(.white)
                    Text("Scannez ce code avec votre téléphone, ou ouvrez \(auth.portalHost) › Extensions, puis collez l’adresse de votre extension. Elle arrive ensuite sur cette Apple TV.")
                        .font(Theme.Typography.body)
                        .foregroundStyle(Theme.Palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Fermer", systemImage: "xmark") { dismiss() }
                        .buttonStyle(PillButtonStyle(kind: .secondary))
                        .padding(.top, Theme.Spacing.m)
                }
                .frame(maxWidth: 760, alignment: .leading)
            }
            .padding(80)
        }
    }
}
