import SwiftUI

/// « Code du profil »: four dots and a digit pad, for the Siri Remote (no system keyboard to dismiss).
/// Used to open a locked profile and to choose its code.
struct ProfileCodePad: View {
    let title: String
    let profile: Profile
    /// Returns false when the code is wrong: the dots shake and clear.
    let onComplete: (String) -> Bool
    let onCancel: () -> Void

    @State private var code = ""
    @State private var wrongAttempts = 0
    @FocusState private var focusedKey: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let rows = [["1", "2", "3"], ["4", "5", "6"], ["7", "8", "9"], ["", "0", "⌫"]]

    var body: some View {
        VStack(spacing: Theme.Spacing.l) {
            ProfileAvatarView(avatar: profile.avatar, size: 120)
            VStack(spacing: Theme.Spacing.xs) {
                Text(title).font(Theme.Typography.pageTitle).tracking(Theme.Typography.displayTracking)
                Text(profile.name).font(Theme.Typography.body).foregroundStyle(Theme.Palette.textSecondary)
            }
            dots
            VStack(spacing: Theme.Spacing.s) {
                ForEach(Self.rows, id: \.self) { row in
                    HStack(spacing: Theme.Spacing.s) {
                        ForEach(row.indices, id: \.self) { index in
                            // A fixed slot for every key, empty included, so the 0 sits under the 8.
                            Group {
                                if row[index].isEmpty { Color.clear } else { keyButton(row[index]) }
                            }
                            .frame(width: 200, height: 120)
                        }
                    }
                }
            }
            .focusSection()
            Button("Annuler", action: onCancel).buttonStyle(PillButtonStyle())
        }
        .foregroundStyle(Theme.Palette.textPrimary)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.Palette.canvas.ignoresSafeArea())
        .defaultFocus($focusedKey, "5")
        .onExitCommand(perform: onCancel)
    }

    private var dots: some View {
        HStack(spacing: Theme.Spacing.l) {
            ForEach(0..<ProfileLockStore.codeLength, id: \.self) { index in
                Circle()
                    .fill(index < code.count ? Theme.Palette.textPrimary : Theme.Palette.surfaceRaised)
                    .frame(width: 28, height: 28)
            }
        }
        .modifier(Shake(attempts: reduceMotion ? 0 : wrongAttempts))
        .animation(.default, value: wrongAttempts)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Code")
        .accessibilityValue("\(code.count) chiffres sur \(ProfileLockStore.codeLength)")
    }

    private func keyButton(_ key: String) -> some View {
        Button {
            press(key)
        } label: {
            Group {
                if key == "⌫" { Image(systemName: "delete.left") } else { Text(key) }
            }
            .font(.system(size: 40, weight: .semibold).monospacedDigit())
            .frame(width: 120, height: 84)
        }
        .buttonStyle(PillButtonStyle())
        .focused($focusedKey, equals: key)
        .accessibilityLabel(key == "⌫" ? "Effacer" : key)
    }

    private func press(_ key: String) {
        if key == "⌫" {
            if !code.isEmpty { code.removeLast() }
            return
        }
        guard code.count < ProfileLockStore.codeLength else { return }
        code.append(key)
        guard code.count == ProfileLockStore.codeLength else { return }
        if !onComplete(code) {
            wrongAttempts += 1
            code = ""
        }
    }
}

/// A short horizontal shake: the code was wrong.
struct Shake: GeometryEffect {
    var attempts: Int
    var animatableData: CGFloat {
        get { CGFloat(attempts) }
        set { attempts = Int(newValue); progress = newValue }
    }
    private var progress: CGFloat = 0

    init(attempts: Int) {
        self.attempts = attempts
        self.progress = CGFloat(attempts)
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: 14 * sin(progress * .pi * 6), y: 0))
    }
}
