import SwiftUI

/// Touch « Qui regarde ? »: switch profile, or manage them (add, edit, delete).
struct MobileProfilesView: View {
    @Environment(ProfileStore.self) private var profiles
    let onSwitched: () -> Void

    @State private var isManaging = false
    @State private var editing: MobileProfileEditorTarget?
    @State private var showsPaywall = false

    private let columns = [GridItem(.adaptive(minimum: 120), spacing: Theme.Spacing.m)]

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.xl) {
                Text(isManaging ? "Gérer les profils" : "Qui regarde ?")
                    .font(.largeTitle.weight(.bold))
                    .foregroundStyle(Theme.Palette.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)

                LazyVGrid(columns: columns, spacing: Theme.Spacing.l) {
                    ForEach(profiles.profiles) { profile in
                        MobileProfileCard(
                            profile: profile,
                            isActive: profile.id == profiles.activeID,
                            isManaging: isManaging
                        ) {
                            if isManaging {
                                editing = .edit(profile)
                            } else {
                                profiles.select(profile.id)
                                onSwitched()
                            }
                        }
                    }
                    if profiles.canAdd {
                        MobileAddProfileCard { editing = .create }
                    }
                }

                HStack(spacing: Theme.Spacing.s) {
                    Button(isManaging ? "Terminé" : "Gérer les profils") {
                        isManaging.toggle()
                    }
                    .buttonStyle(.bordered)
                    if !profiles.canAdd {
                        Button("Débloquer plus de profils") { showsPaywall = true }
                            .buttonStyle(.borderedProminent)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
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
        .sheet(item: $editing) { target in
            MobileProfileEditorView(target: target)
        }
        .fullScreenCover(isPresented: $showsPaywall) {
            MobileSubscriptionPaywallView()
        }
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

    var body: some View {
        Button(action: action) {
            VStack(spacing: Theme.Spacing.s) {
                Circle()
                    .strokeBorder(Theme.Palette.textTertiary, style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                    .frame(width: 96, height: 96)
                    .padding(6)
                    .overlay {
                        Image(systemName: "plus")
                            .font(.system(size: 36, weight: .semibold))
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
