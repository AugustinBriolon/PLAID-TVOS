import SwiftUI

/// Touch « Qui regarde ? »: switch profile, or manage them (add, edit, delete).
struct MobileProfilesView: View {
    @Environment(ProfileStore.self) private var profiles
    @Environment(ProfileLockStore.self) private var locks
    @Environment(\.dismiss) private var dismiss
    @State private var unlocking: CodeRequest?
    @State private var enteredCode = ""
    @State private var wrongCode = false
    let onSwitched: () -> Void

    @State private var isManaging = false
    @State private var editing: MobileProfileEditorTarget?
    @State private var showsPaywall = false

    private static let slotWidth: CGFloat = 170
    private static let manageHeight: CGFloat = 50
    private var slotCount: Int { profiles.profiles.count + (profiles.canAdd ? 1 : 0) }

    var body: some View {
        NavigationStack {
            page
                .toolbarBackground(.hidden, for: .navigationBar)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Fermer", systemImage: "xmark") { dismiss() }
                            .labelStyle(.iconOnly)
                            .tint(Theme.Palette.textPrimary)
                    }
                }
        }
        .sheet(item: $editing) { target in
            MobileProfileEditorView(target: target)
        }
        .fullScreenCover(isPresented: $showsPaywall) {
            MobileSubscriptionPaywallView()
        }
        .alert("Code du profil", isPresented: Binding(get: { unlocking != nil }, set: { if !$0 { unlocking = nil } })) {
            SecureField("4 chiffres", text: $enteredCode).keyboardType(.numberPad)
            Button("Ouvrir") {
                guard let request = unlocking else { return }
                let code = enteredCode
                enteredCode = ""
                if locks.unlock(request.profile.id, code: code) {
                    unlocking = nil
                    request.then()
                } else {
                    wrongCode = true
                }
            }
            Button("Annuler", role: .cancel) { enteredCode = ""; unlocking = nil }
        } message: {
            Text(unlocking.map { "« \($0.profile.name) » est protégé par un code." } ?? "")
        }
        .alert("Code incorrect", isPresented: $wrongCode) {
            Button("OK", role: .cancel) { unlocking = nil }
        }
    }

    private var page: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.xl) {
                Text(isManaging ? "Gérer les profils" : "Qui regarde ?")
                    .font(.largeTitle.weight(.bold))
                    .foregroundStyle(Theme.Palette.textPrimary)
                    .multilineTextAlignment(.center)

                EvenColumnGrid(minimum: 120, spacing: Theme.Spacing.m, rowSpacing: Theme.Spacing.l) {
                    ForEach(profiles.profiles) { profile in
                        MobileProfileCard(
                            profile: profile,
                            isActive: profile.id == profiles.activeID,
                            isManaging: isManaging
                        ) {
                            let open = {
                                if isManaging {
                                    editing = .edit(profile)
                                } else {
                                    profiles.select(profile.id)
                                    onSwitched()
                                }
                            }
                            if locks.needsCode(profile.id) { unlocking = CodeRequest(profile: profile, then: open) } else { open() }
                        }
                    }
                    if profiles.canAdd {
                        MobileAddProfileCard { editing = .create }
                    }
                }
                // Only as wide as its cards need, so one or two profiles sit in the middle under the title.
                .frame(maxWidth: CGFloat(slotCount) * Self.slotWidth)

                VStack(spacing: Theme.Spacing.m) {
                    manageButton
                    // Only when a higher offer has more profiles: at Ultra's six there is nothing to unlock.
                    if !profiles.canAdd, profiles.profiles.count < ProfileStore.maxProfiles {
                        Button("Débloquer plus de profils", systemImage: "sparkles") { showsPaywall = true }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.Palette.textSecondary)
                            .frame(minHeight: 44)
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .padding(Theme.Spacing.l)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .background {
            ZStack {
                Theme.Palette.canvas
                RadialGradient(
                    colors: [profiles.active.avatar.color.color.opacity(0.28), .clear],
                    center: .top,
                    startRadius: 0,
                    endRadius: 520
                )
            }
            .ignoresSafeArea()
        }
    }

    /// A quiet capsule at rest, filled white while managing, when "Terminé" is the thing to do.
    /// A rounded rectangle, so a label wrapping at accessibility sizes stays inside.
    private var manageButton: some View {
        let shape = RoundedRectangle(cornerRadius: Self.manageHeight / 2, style: .continuous)
        return Button {
            withAnimation(Theme.Motion.fade) { isManaging.toggle() }
        } label: {
            Label(isManaging ? "Terminé" : "Gérer les profils", systemImage: isManaging ? "checkmark" : "pencil")
                .font(.headline)
                .foregroundStyle(isManaging ? Theme.Palette.canvas : Theme.Palette.textPrimary)
                .padding(.horizontal, Theme.Spacing.l)
                .padding(.vertical, Theme.Spacing.s)
                .frame(minHeight: Self.manageHeight)
                .background(isManaging ? Theme.Palette.textPrimary : Theme.Palette.surfaceRaised, in: shape)
                .contentShape(shape)
        }
        .buttonStyle(.plain)
    }
}

enum MobileProfileEditorTarget: Identifiable {
    case create
    case edit(Profile)

    var id: String {
        switch self {
        case .create: "create"
        case .edit(let profile): profile.id.uuidString
        }
    }
}

private struct MobileProfileCard: View {
    let profile: Profile
    let isActive: Bool
    let isManaging: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: Theme.Spacing.s) {
                ProfileAvatarView(avatar: profile.avatar, size: 96)
                    .padding(6)
                    .overlay {
                        Circle().strokeBorder(Theme.Palette.focusRing, lineWidth: isActive ? 3 : 0)
                    }
                    .overlay(alignment: .bottomTrailing) {
                        if isManaging {
                            Image(systemName: "pencil.circle.fill")
                                .font(.title2)
                                .foregroundStyle(.white, Theme.Palette.accent)
                        }
                    }
                Text(profile.name)
                    .font(.headline)
                    .foregroundStyle(isActive ? Theme.Palette.textPrimary : Theme.Palette.textSecondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isManaging ? "Modifier \(profile.name)" : profile.name)
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }
}

private struct MobileAddProfileCard: View {
    let action: () -> Void
    @ScaledMetric(relativeTo: .title) private var plusSize: CGFloat = 36

    var body: some View {
        Button(action: action) {
            VStack(spacing: Theme.Spacing.s) {
                Circle()
                    .strokeBorder(Theme.Palette.textTertiary, style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                    .frame(width: 96, height: 96)
                    .padding(6)
                    .overlay {
                        Image(systemName: "plus")
                            .font(.system(size: plusSize, weight: .semibold))
                            .foregroundStyle(Theme.Palette.textSecondary)
                    }
                Text("Ajouter")
                    .font(.headline)
                    .foregroundStyle(Theme.Palette.textSecondary)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Ajouter un profil")
    }
}
