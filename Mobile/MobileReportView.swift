import SwiftUI

/// « Signaler un problème » / « Proposer une idée » (ADR 0055): a free text, sent with the app version and device.
struct MobileReportView: View {
    let kind: Report.Kind
    @Environment(AuthService.self) private var auth
    @Environment(\.dismiss) private var dismiss
    @State private var message = ""
    @State private var wantsReply = false
    @State private var isSending = false
    @State private var errorMessage: String?
    @State private var sent = false
    @FocusState private var editing: Bool

    private var title: String { kind == .idea ? "Proposer une idée" : "Signaler un problème" }
    private var prompt: String {
        kind == .idea ? "Qu’aimeriez-vous voir dans Plaid ?" : "Que s’est-il passé ? Sur quel film ou quelle série ?"
    }
    private var trimmed: String { message.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        Form {
            Section {
                TextField(prompt, text: $message, axis: .vertical)
                    .lineLimit(6...12)
                    .focused($editing)
            } footer: {
                Text("La version de l’app et le modèle de l’appareil sont joints au message.")
            }
            Section {
                Toggle("Je souhaite une réponse", isOn: $wantsReply)
            } footer: {
                if wantsReply { Text("Réponse envoyée à \(auth.accountEmail ?? "l’adresse du compte").") }
            }
            Section {
                // In the form, not the toolbar: the settings sheet already has its « OK » there.
                Button(action: send) {
                    HStack {
                        Spacer()
                        if isSending { ProgressView() } else { Text("Envoyer").fontWeight(.semibold) }
                        Spacer()
                    }
                }
                .disabled(trimmed.isEmpty || isSending)
            } footer: {
                if let errorMessage {
                    Label(errorMessage, systemImage: "exclamationmark.circle.fill").foregroundStyle(Theme.Palette.danger)
                }
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        // After the push: raising the keyboard during the slide made the page stutter.
        .task {
            try? await Task.sleep(for: .milliseconds(450))
            editing = true
        }
        .alert("Merci !", isPresented: $sent) {
            Button("OK") { dismiss() }
        } message: {
            Text(kind == .idea ? "Votre idée est bien arrivée." : "Votre signalement est bien arrivé.")
        }
    }

    private func send() {
        isSending = true
        errorMessage = nil
        Task {
            do {
                try await auth.send(Report(kind: kind, message: trimmed, wantsReply: wantsReply), platform: "ios")
                sent = true
            } catch {
                errorMessage = error.localizedDescription
            }
            isSending = false
        }
    }
}
