import SwiftUI

/// Account sheet: sign in or create an account, then see the plan, the extensions and the sync state.
/// Same `AuthService` and `CloudSyncEngine` calls as the Apple TV settings.
struct MobileAccountView: View {
    @Environment(AuthService.self) private var auth
    @Environment(CloudSyncEngine.self) private var syncEngine
    @Environment(ExtensionStore.self) private var extensions
    @Environment(\.dismiss) private var dismiss

    @State private var email = ""
    @State private var password = ""
    @State private var isSubmitting = false
    @State private var errorMessage: String?
    @State private var confirmsSignOut = false
    @State private var confirmsDeletion = false

    var body: some View {
        NavigationStack {
            Form {
                if auth.isAuthenticated { account } else { signIn }
            }
            .navigationTitle("Compte")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("OK") { dismiss() } }
            }
        }
    }

    // MARK: - Signed out

    @ViewBuilder
    private var signIn: some View {
        Section {
            TextField("E-mail", text: $email)
                .textContentType(.username)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            SecureField("Mot de passe", text: $password)
                .textContentType(.password)
        } footer: {
            if let errorMessage { Text(errorMessage).foregroundStyle(.red) }
        }
        Section {
            Button("Se connecter") { submit(register: false) }
            Button("Créer un compte") { submit(register: true) }
        }
        .disabled(email.isEmpty || password.isEmpty || isSubmitting)
    }

    private func submit(register: Bool) {
        isSubmitting = true
        errorMessage = nil
        Task {
            defer { isSubmitting = false }
            do {
                if register {
                    try await auth.register(email: email, password: password)
                } else {
                    try await auth.login(email: email, password: password)
                }
                password = ""
                await syncEngine.sync()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    // MARK: - Signed in

    @ViewBuilder
    private var account: some View {
        Section {
            LabeledContent("E-mail", value: auth.accountEmail ?? "")
            LabeledContent("Offre", value: auth.plan.rawValue.capitalized)
        }
        Section {
            LabeledContent("Extensions actives", value: "\(extensions.activeURLs.count)")
        } footer: {
            Text("Les extensions se gèrent sur \(auth.portalHost).")
        }
        Section {
            Button(syncEngine.isSyncing ? "Synchronisation…" : "Synchroniser") { Task { await syncEngine.sync() } }
                .disabled(syncEngine.isSyncing)
        } footer: {
            if let error = syncEngine.syncError {
                Text(error).foregroundStyle(.red)
            } else if let date = syncEngine.lastSyncDate {
                Text("Dernière synchronisation : \(date.formatted(date: .abbreviated, time: .shortened))")
            }
        }
        Section {
            Button("Se déconnecter") { confirmsSignOut = true }
            Button("Supprimer le compte", role: .destructive) { confirmsDeletion = true }
        } footer: {
            if let errorMessage { Text(errorMessage).foregroundStyle(.red) }
        }
        .confirmationDialog("Se déconnecter ?", isPresented: $confirmsSignOut, titleVisibility: .visible) {
            Button("Se déconnecter", role: .destructive) {
                // Token first, so nothing pushes the emptied household to the account.
                auth.logout()
                syncEngine.clearLocalHousehold()
            }
        } message: {
            Text("Les profils, Ma liste et la progression de cet appareil seront retirés. Ils restent sur votre compte.")
        }
        .confirmationDialog("Supprimer définitivement le compte ?", isPresented: $confirmsDeletion, titleVisibility: .visible) {
            Button("Supprimer le compte", role: .destructive) { deleteAccount() }
        } message: {
            Text("Profils, Ma liste, progression et appareils synchronisés seront effacés immédiatement. Cette action est définitive.")
        }
    }

    private func deleteAccount() {
        Task {
            do {
                try await auth.deleteAccount()
                syncEngine.clearLocalHousehold()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
