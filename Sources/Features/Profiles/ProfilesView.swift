import SwiftUI

/// "Qui regarde ?": switch profile, or manage them (add, edit, delete).
struct ProfilesView: View {
    @Environment(ProfileStore.self) private var profiles
    @Environment(ProfileLockStore.self) private var locks
    /// Called after a profile was chosen, so the app can go back to the home page.
    let onSwitched: () -> Void

    @State private var isManaging = false
    @State private var editing: ProfileEditorTarget?
    @State private var showsPaywall = false
    /// A locked profile waiting for its code, and what to do once it is right.
    @State private var unlocking: CodeRequest?
    @FocusState private var focus: UUID?

    private var slotCount: Int {
        profiles.profiles.count + (profiles.canAdd ? 1 : 0)
    }

    /// One row whatever the count: the cards shrink instead of wrapping to a second, off-centre row.
    private var cardWidth: CGFloat {
        ProfileGridLayout.cardWidth(slots: slotCount, spacing: Theme.Spacing.xl)
    }

    var body: some View {
        VStack(spacing: Theme.Spacing.xl) {
            Text(isManaging ? "Gérer les profils" : "Qui regarde ?")
                .font(Theme.Typography.pageTitle).tracking(Theme.Typography.displayTracking)
                .foregroundStyle(Theme.Palette.textPrimary)
            HStack(alignment: .top, spacing: Theme.Spacing.xl) {
                ForEach(profiles.profiles) { profile in
                    ProfileCard(profile: profile, width: cardWidth, isActive: profile.id == profiles.activeID, isManaging: isManaging,
                                isLocked: locks.isLocked(profile.id)) {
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
                    .focused($focus, equals: profile.id)
                }
                if profiles.canAdd {
                    AddProfileCard(width: cardWidth) { editing = .create }
                }
            }
            .frame(maxWidth: .infinity) // centre the row as the count grows or shrinks
            .animation(Theme.Motion.fade, value: slotCount)
            .focusSection()
            HStack(spacing: Theme.Spacing.m) {
                Button(isManaging ? "Terminé" : "Gérer les profils", systemImage: isManaging ? "checkmark" : "pencil") {
                    isManaging.toggle()
                }
                .buttonStyle(PillButtonStyle(kind: isManaging ? .primary : .secondary))
                // Only when a higher offer has more profiles: at Ultra's six there is nothing to unlock.
                if !profiles.canAdd, profiles.profiles.count < ProfileStore.maxProfiles {
                    Button("Débloquer plus de profils", systemImage: "sparkles") {
                        showsPaywall = true
                    }
                    .buttonStyle(PillButtonStyle(kind: .primary))
                }
            }
            // Full width: the buttons are centred, so from a card at either end nothing was straight below
            // and "down" was refused.
            .frame(maxWidth: .infinity)
            .focusSection()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            ZStack {
                Theme.Palette.canvas
                // The page takes the colour of the profile being looked at.
                RadialGradient(colors: [tint.opacity(0.30), .clear], center: .top, startRadius: 0, endRadius: 1100)
                    .animation(Theme.Motion.fade, value: tint)
            }
            .ignoresSafeArea()
        }
        .opensRailOnExit()
        #if DEBUG
        // Store-screenshot automation: `-plaidDebugCodePad YES` shows the code pad for the active profile.
        .onAppear {
            if UserDefaults.standard.bool(forKey: "plaidDebugCodePad") { unlocking = CodeRequest(profile: profiles.active, then: {}) }
        }
        #endif
        .fullScreenCover(item: $editing) { target in
            ProfileEditorView(target: target)
        }
        .fullScreenCover(isPresented: $showsPaywall) {
            SubscriptionPaywallView()
        }
        .fullScreenCover(item: $unlocking) { request in
            ProfileCodePad(title: "Code du profil", profile: request.profile) { code in
                guard locks.unlock(request.profile.id, code: code) else { return false }
                unlocking = nil
                request.then()
                return true
            } onCancel: { unlocking = nil }
        }
    }
}

extension ProfilesView {
    /// Colour of the focused profile, or of the active one while focus is elsewhere.
    fileprivate var tint: Color {
        let shown = profiles.profiles.first { $0.id == focus } ?? profiles.active
        return shown.avatar.color.color
    }
}

enum ProfileEditorTarget: Identifiable {
    case create
    case edit(Profile)

    var id: String {
        switch self {
        case .create: return "create"
        case .edit(let profile): return profile.id.uuidString
        }
    }
}

private struct ProfileCard: View {
    let profile: Profile
    let width: CGFloat
    let isActive: Bool
    let isManaging: Bool
    var isLocked = false
    let action: () -> Void

    private var scale: CGFloat { ProfileGridLayout.scale(cardWidth: width) }

    var body: some View {
        Button(action: action) {
            VStack(spacing: Theme.Spacing.m) {
                ProfileAvatarView(avatar: profile.avatar, size: width - ProfileGridLayout.avatarInset)
                    // The active profile wears a white ring, set off from the disc.
                    .padding(10)
                    .overlay {
                        Circle().strokeBorder(Theme.Palette.focusRing, lineWidth: isActive ? 5 : 0)
                    }
                    .overlay(alignment: .bottomTrailing) {
                        if isManaging {
                            Image(systemName: "pencil.circle.fill")
                                .font(.system(size: 54 * scale))
                                .foregroundStyle(.white, Theme.Palette.accent)
                                .offset(x: 4, y: 4)
                        } else if isLocked {
                            Image(systemName: "lock.circle.fill")
                                .font(.system(size: 54 * scale))
                                .foregroundStyle(.white, Color.black.opacity(0.7))
                                .offset(x: 4, y: 4)
                        }
                    }
                Text(profile.name)
                    .font(Theme.Typography.cardTitle)
                    .foregroundStyle(isActive ? Theme.Palette.textPrimary : Theme.Palette.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(width: width)
        }
        .buttonStyle(AvatarButtonStyle())
        .accessibilityLabel(isManaging ? "Modifier \(profile.name)" : profile.name)
        .accessibilityHint(isLocked ? "Protégé par un code" : "")
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }
}

private struct AddProfileCard: View {
    let width: CGFloat
    let action: () -> Void

    private var avatarSize: CGFloat { width - ProfileGridLayout.avatarInset }

    var body: some View {
        Button(action: action) {
            VStack(spacing: Theme.Spacing.m) {
                Circle()
                    .strokeBorder(Theme.Palette.textTertiary, style: StrokeStyle(lineWidth: 4, dash: [14, 10]))
                    .frame(width: avatarSize, height: avatarSize)
                    .padding(10)
                    .overlay {
                        Image(systemName: "plus")
                            .font(.system(size: 76 * ProfileGridLayout.scale(cardWidth: width), weight: .semibold))
                            .foregroundStyle(Theme.Palette.textSecondary)
                    }
                Text("Ajouter un profil")
                    .font(Theme.Typography.cardTitle)
                    .foregroundStyle(Theme.Palette.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(width: width)
        }
        .buttonStyle(AvatarButtonStyle())
        .accessibilityLabel("Ajouter un profil")
    }
}
