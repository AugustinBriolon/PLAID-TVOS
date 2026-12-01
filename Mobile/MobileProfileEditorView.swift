import SwiftUI

/// Create or edit a profile on iPhone / iPad: name, color, symbol, and (when editing) delete.
struct MobileProfileEditorView: View {
    let target: MobileProfileEditorTarget

    @Environment(ProfileStore.self) private var profiles
    @Environment(ProfileLockStore.self) private var locks
    @Environment(\.dismiss) private var dismiss
    @State private var newCode = ""

    @State private var name = ""
    @State private var avatar = ProfileAvatar(color: .blue, symbol: .face)
    @State private var errorMessage: String?
    @State private var confirmsDelete = false
    @State private var didLoad = false
    /// A choice's disc: 44 pt, the smallest target, then as large as the glyph it holds.
    @ScaledMetric(relativeTo: .body) private var choiceSize: CGFloat = 44

    private var editedProfile: Profile? {
        if case .edit(let profile) = target { return profile }
        return nil
    }

    var body: some View {
        NavigationStack {
            Form {
                // The avatar has no row background: in the name's section it left an empty row and a separator above the field.
                Section {
                    ProfileAvatarView(avatar: avatar, size: 120)
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                }
                Section("Nom") {
                    TextField("Nom du profil", text: $name)
                        .textInputAutocapitalization(.words)
                }
                Section("Couleur") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: max(44, choiceSize)), spacing: Theme.Spacing.s)], spacing: Theme.Spacing.s) {
                        ForEach(AvatarColor.allCases, id: \.self) { color in
                            Button {
                                avatar.color = color
                            } label: {
                                Circle()
                                    .fill(color.color)
                                    .frame(width: max(44, choiceSize), height: max(44, choiceSize))
                                    .overlay {
                                        if avatar.color == color {
                                            Image(systemName: "checkmark")
                                                .font(.body.weight(.bold))
                                                .foregroundStyle(.white)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(color.title)
                            .accessibilityAddTraits(avatar.color == color ? .isSelected : [])
                        }
                    }
                    .padding(.vertical, Theme.Spacing.xxs)
                }
                Section("Pictogramme") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: max(44, choiceSize)), spacing: Theme.Spacing.s)], spacing: Theme.Spacing.s) {
                        ForEach(AvatarSymbol.allCases, id: \.self) { symbol in
                            Button {
                                avatar.symbol = symbol
                            } label: {
                                Image(systemName: symbol.rawValue)
                                    .font(.body.weight(.semibold))
                                    .frame(width: max(44, choiceSize), height: max(44, choiceSize))
                                    .foregroundStyle(avatar.symbol == symbol ? Color.black : Theme.Palette.textPrimary)
                                    .background(avatar.symbol == symbol ? Color.white : Theme.Palette.surfaceRaised, in: Circle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(symbol.title)
                            .accessibilityAddTraits(avatar.symbol == symbol ? .isSelected : [])
                        }
                    }
                    .padding(.vertical, Theme.Spacing.xxs)
                }
                if let profile = editedProfile {
                    Section {
                        if locks.isLocked(profile.id) {
                            Button("Retirer le code", role: .destructive) { locks.removeCode(for: profile.id) }
                        }
                        SecureField(locks.isLocked(profile.id) ? "Nouveau code (4 chiffres)" : "Code (4 chiffres)", text: $newCode)
                            .keyboardType(.numberPad)
                            .textContentType(.oneTimeCode)
                    } header: {
                        Text("Code du profil")
                    } footer: {
                        Text("Demandé pour ouvrir ce profil sur cet appareil uniquement, puis après 10 minutes hors de Plaid.")
                    }
                }
                if let errorMessage {
                    Section {
                        Text(errorMessage).foregroundStyle(Theme.Palette.danger)
                    }
                }
                if editedProfile != nil, profiles.profiles.count > 1 {
                    Section {
                        Button("Supprimer le profil", role: .destructive) { confirmsDelete = true }
                            .foregroundStyle(Theme.Palette.danger)
                    }
                }
            }
            .navigationTitle(editedProfile == nil ? "Ajouter un profil" : "Modifier le profil")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer", action: save)
                }
            }
            .onAppear(perform: load)
            .confirmationDialog(
                "Supprimer le profil « \(editedProfile?.name ?? "") » ?",
                isPresented: $confirmsDelete,
                titleVisibility: .visible
            ) {
                Button("Supprimer", role: .destructive, action: delete)
                Button("Annuler", role: .cancel) {}
            } message: {
                Text("Sa liste et sa progression de lecture seront perdues. Cette action est définitive.")
            }
        }
    }

    private func load() {
        guard !didLoad else { return }
        didLoad = true
        if let profile = editedProfile {
            name = profile.name
            avatar = profile.avatar
        } else {
            name = "Profil \(profiles.profiles.count + 1)"
            avatar = .suggested(avoiding: profiles.profiles)
        }
    }

    private func save() {
        do {
            if let profile = editedProfile {
                if !newCode.isEmpty {
                    guard ProfileLockStore.isValidCode(newCode) else {
                        errorMessage = "Le code doit faire 4 chiffres."
                        return
                    }
                    guard locks.setCode(newCode, for: profile.id) else {
                        errorMessage = "Le code n’a pas pu être enregistré."
                        return
                    }
                }
                try profiles.update(profile.id, name: name, avatar: avatar)
            } else {
                try profiles.create(name: name, avatar: avatar)
            }
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func delete() {
        guard let profile = editedProfile else { return }
        do {
            try profiles.delete(profile.id)
            locks.removeCode(for: profile.id)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
