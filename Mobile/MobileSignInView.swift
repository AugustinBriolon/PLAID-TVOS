import SwiftUI

/// Full-screen sign-in: one page for "Se connecter" and "Créer un compte", same `AuthService` calls as the Apple TV.
struct MobileSignInView: View {
    /// Title of the dismiss button: "Plus tard" on first launch, "Fermer" from the account button.
    let dismissTitle: String
    let onDismiss: () -> Void

    @Environment(AuthService.self) private var auth
    @Environment(CloudSyncEngine.self) private var syncEngine
    @Environment(ProfileStore.self) private var profiles

    private enum Mode { case signIn, register }
    private enum Field { case email, password }

    @State private var mode = Mode.signIn
    @ScaledMetric(relativeTo: .largeTitle) private var wordmarkSize: CGFloat = 44
    @State private var email = ""
    @State private var password = ""
    @State private var isSubmitting = false
    @State private var errorMessage: String?
    @FocusState private var focus: Field?

    private var canSubmit: Bool { !email.isEmpty && password.count >= 6 && !isSubmitting }

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Theme.Palette.accent.opacity(0.35), Theme.Palette.canvas, Theme.Palette.canvas],
                startPoint: .top, endPoint: .bottom
            )
            .ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                    header
                    // Signed out by the account (device limit, removed elsewhere): say why, as the Apple TV does.
                    if let reason = auth.signedOutMessage {
                        Label("Cet appareil a été déconnecté. \(reason)", systemImage: "iphone.slash")
                            .font(.footnote)
                            .foregroundStyle(Theme.Palette.textSecondary)
                    }
                    fields
                    if let errorMessage {
                        Label(errorMessage, systemImage: "exclamationmark.circle.fill")
                            .font(.footnote)
                            .foregroundStyle(Theme.Palette.danger)
                    }
                    submitButton
                    switchModeButton
                }
                .padding(.horizontal, Theme.Spacing.l)
                .padding(.top, 72)
                .frame(maxWidth: 480)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .overlay(alignment: .topTrailing) {
            Button(dismissTitle, action: onDismiss)
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.Palette.textSecondary)
                .padding(Theme.Spacing.m)
        }
        .foregroundStyle(Theme.Palette.textPrimary)
        .onChange(of: auth.isAuthenticated) { _, signedIn in if signedIn { onDismiss() } }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text("Plaid")
                .font(.system(size: wordmarkSize, weight: .black))
                .foregroundStyle(Theme.Palette.accent)
            Text(mode == .signIn ? "Connexion" : "Créer un compte")
                .font(.largeTitle.weight(.bold))
            Text("Votre compte Plaid réunit vos profils, Ma liste, votre progression et vos extensions sur tous vos écrans.")
                .font(.callout)
                .foregroundStyle(Theme.Palette.textSecondary)
        }
    }

    private var fields: some View {
        VStack(spacing: Theme.Spacing.s) {
            TextField("E-mail", text: $email, prompt: Text("E-mail").foregroundStyle(Theme.Palette.textTertiary))
                .textContentType(.username)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.next)
                .focused($focus, equals: .email)
                .onSubmit { focus = .password }
                .modifier(MobileFieldStyle())
            SecureField("Mot de passe", text: $password, prompt: Text("Mot de passe").foregroundStyle(Theme.Palette.textTertiary))
                .textContentType(mode == .signIn ? .password : .newPassword)
                .submitLabel(.go)
                .focused($focus, equals: .password)
                .onSubmit { if canSubmit { submit() } }
                .modifier(MobileFieldStyle())
            if mode == .register {
                Text("6 caractères minimum.")
                    .font(.footnote)
                    .foregroundStyle(Theme.Palette.textTertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var submitButton: some View {
        Button(action: submit) {
            ZStack {
                Text(mode == .signIn ? "Se connecter" : "Créer mon compte").opacity(isSubmitting ? 0 : 1)
                if isSubmitting { ProgressView().tint(Theme.Palette.canvas) }
            }
            .font(.headline)
            .frame(maxWidth: .infinity)
            .padding(.vertical, Theme.Spacing.m)
            .background(Theme.Palette.textPrimary, in: RoundedRectangle(cornerRadius: Theme.Radius.button))
            .foregroundStyle(Theme.Palette.canvas)
        }
        .disabled(!canSubmit)
        .opacity(canSubmit || isSubmitting ? 1 : 0.5)
    }

    private var switchModeButton: some View {
        Button {
            withAnimation(.snappy) { mode = mode == .signIn ? .register : .signIn }
            errorMessage = nil
        } label: {
            Text(mode == .signIn ? "Pas encore de compte ? **Créer un compte**" : "Déjà un compte ? **Se connecter**")
                .font(.subheadline)
                .foregroundStyle(Theme.Palette.textSecondary)
                .frame(maxWidth: .infinity)
        }
    }

    private func submit() {
        focus = nil
        isSubmitting = true
        errorMessage = nil
        Task {
            defer { isSubmitting = false }
            do {
                if mode == .register {
                    try await auth.register(email: email, password: password)
                } else {
                    try await auth.login(email: email, password: password)
                }
                password = ""
                await syncEngine.sync()
                // Same as the Apple TV pairing sheet: ask who is watching after the household lands.
                profiles.requestProfilePicker()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

private struct MobileFieldStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(Theme.Spacing.m)
            .background(Theme.Palette.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.button))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.button).strokeBorder(Theme.Palette.surfaceRaised))
    }
}
