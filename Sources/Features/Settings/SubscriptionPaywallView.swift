import StoreKit
import SwiftUI

/// Full-screen Free / Pro / Ultra for the Apple TV (ADR 0050): the focused offer is the chosen one, and one red
/// button under the cards buys it. The cards arrive in a cascade, the period highlight slides, prices roll, the
/// chosen card takes Plaid's red. Reduce Motion keeps fades only.
struct SubscriptionPaywallView: View {
    @Environment(AuthService.self) private var auth
    @Environment(EntitlementStore.self) private var entitlements
    @Environment(CloudSyncEngine.self) private var syncEngine
    @Environment(ProfileStore.self) private var profiles
    @Environment(ExtensionStore.self) private var extensions
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var period: BillingPeriod = .yearly
    @State private var selected: PlaidPlan = .ultra
    @State private var appeared = false
    @FocusState private var focus: PaywallFocus?
    @Namespace private var periodPill

    private enum BillingPeriod: String, CaseIterable, Identifiable {
        case monthly, yearly
        var id: Self { self }
        var title: String { self == .monthly ? "Mensuel" : "Annuel" }
    }

    private enum PaywallFocus: Hashable {
        case close
        case period(BillingPeriod)
        case plan(PlaidPlan)
        case buy
        case restore
        case lifetime
    }

    private static let plans: [PlaidPlan] = [.ultra, .pro, .free]

    var body: some View {
        ZStack {
            background
            VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                header
                periodPicker
                plansRow
                buyRow
                footer
            }
            .padding(.horizontal, Theme.Spacing.gutter)
            .padding(.vertical, Theme.Spacing.xl)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .focusSection()
        .defaultFocus($focus, .buy)
        .onExitCommand { dismiss() }
        // The focused offer is the chosen one.
        .onChange(of: focus) { _, new in
            if case .plan(let plan) = new {
                withAnimation(reduceMotion ? nil : .spring(duration: 0.35, bounce: 0.15)) { selected = plan }
            }
        }
        .onAppear {
            if auth.plan == .ultra || auth.plan == .pro { selected = auth.plan }
            appeared = true
        }
        .task {
            auth.reportPaywallView(platform: "tvos")
            if entitlements.products.isEmpty { await entitlements.loadProducts() }
            if focus == nil { focus = .buy }
        }
    }

    // MARK: - Pieces

    private var background: some View {
        ZStack {
            Theme.Palette.canvas
            RadialGradient(colors: [Theme.Palette.accent.opacity(0.28), .clear], center: .top, startRadius: 40, endRadius: 900)
            RadialGradient(colors: [Color.white.opacity(0.05), .clear], center: .bottomLeading, startRadius: 20, endRadius: 700)
        }
        .ignoresSafeArea()
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                Text("Tout Plaid, pour tout le foyer")
                    .font(Theme.Typography.pageTitle)
                    .tracking(Theme.Typography.displayTracking)
                    .foregroundStyle(Theme.Palette.textPrimary)
                Text("Profils, synchronisation et appareils suivent votre compte, sur tous vos écrans.")
                    .font(Theme.Typography.body)
                    .foregroundStyle(Theme.Palette.textSecondary)
                    .frame(maxWidth: 980, alignment: .leading)
            }
            Spacer(minLength: Theme.Spacing.l)
            Button("Fermer", systemImage: "xmark") { dismiss() }
                .buttonStyle(PillButtonStyle())
                .focused($focus, equals: .close)
        }
        .opacity(appeared ? 1 : 0)
        .animation(.easeOut(duration: 0.4), value: appeared)
    }

    /// A white highlight slides between the two periods; the yearly one shows its real saving.
    private var periodPicker: some View {
        HStack(spacing: Theme.Spacing.s) {
            ForEach(BillingPeriod.allCases) { option in
                Button {
                    withAnimation(reduceMotion ? nil : .spring(duration: 0.35, bounce: 0.15)) { period = option }
                } label: {
                    HStack(spacing: Theme.Spacing.xs) {
                        Text(option.title)
                        if option == .yearly, let saving = yearlySaving {
                            Text("−\(saving) %")
                                .font(Theme.Typography.badge)
                                .padding(.horizontal, Theme.Spacing.xs)
                                .padding(.vertical, 2)
                                .background(Theme.Palette.accent, in: Capsule())
                                .foregroundStyle(.white)
                        }
                    }
                    .font(Theme.Typography.button)
                    .foregroundStyle(period == option ? Color.black : Theme.Palette.textPrimary)
                    .padding(.horizontal, Theme.Spacing.l)
                    .padding(.vertical, Theme.Spacing.s)
                    .background {
                        if period == option {
                            Capsule().fill(.white).matchedGeometryEffect(id: "pill", in: periodPill)
                        }
                    }
                }
                .buttonStyle(PaywallLiftStyle())
                .focused($focus, equals: .period(option))
                .accessibilityAddTraits(period == option ? .isSelected : [])
            }
        }
        .padding(Theme.Spacing.xxs)
        .background(Theme.Palette.surface, in: Capsule())
        .focusSection()
        .opacity(appeared ? 1 : 0)
        .animation(.easeOut(duration: 0.4).delay(0.05), value: appeared)
    }

    private var plansRow: some View {
        HStack(alignment: .top, spacing: Theme.Spacing.l) {
            ForEach(Array(Self.plans.enumerated()), id: \.element) { index, plan in
                planCard(plan)
                    .opacity(appeared ? 1 : 0)
                    .offset(y: appeared || reduceMotion ? 0 : 40)
                    .animation(.spring(duration: 0.55, bounce: 0.2).delay(0.1 + 0.09 * Double(index)), value: appeared)
            }
        }
        .focusSection()
    }

    private func planCard(_ plan: PlaidPlan) -> some View {
        let limits = PlanLimits.forPlan(plan)
        let isSelected = selected == plan
        let isCurrent = auth.plan == plan
        return Button {
            // A click on an offer confirms it: on to the buy button.
            selected = plan
            focus = .buy
        } label: {
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                HStack(alignment: .firstTextBaseline) {
                    Text(Self.title(plan))
                        .font(Theme.Typography.rowTitle)
                        .foregroundStyle(Theme.Palette.textPrimary)
                    if isCurrent {
                        badge("Actuelle", fill: Theme.Palette.surfaceRaised, ink: Theme.Palette.textPrimary)
                    } else if plan == .ultra {
                        badge("Le plus complet", fill: .white, ink: .black)
                    }
                    Spacer()
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 34))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(isSelected ? .white : Theme.Palette.textTertiary, isSelected ? Theme.Palette.accent : .clear)
                        .contentTransition(.symbolEffect(.replace))
                }
                price(plan)
                VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                    featureRow(limits.profilesLabel)
                    featureRow("\(limits.appleDevicesLabel) : Apple TV, iPhone, iPad")
                    featureRow(limits.cloudSync ? "Synchronisation sur tous vos écrans" : "Données gardées sur cette Apple TV")
                }
                .opacity(isSelected ? 1 : 0.55)
            }
            .padding(Theme.Spacing.l)
            .frame(maxWidth: .infinity, minHeight: 360, alignment: .topLeading)
            .background { PlanCardChrome(selected: isSelected) }
        }
        .buttonStyle(PlanCardButtonStyle())
        .focused($focus, equals: .plan(plan))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func badge(_ text: String, fill: Color, ink: Color) -> some View {
        Text(text)
            .font(Theme.Typography.badge)
            .foregroundStyle(ink)
            .padding(.horizontal, Theme.Spacing.s)
            .padding(.vertical, Theme.Spacing.xxs)
            .background(fill, in: Capsule())
    }

    /// The price rolls from one period to the other; the free week shows as a red badge.
    @ViewBuilder
    private func price(_ plan: PlaidPlan) -> some View {
        if plan == .free {
            Text("Gratuit").font(Theme.Typography.cardTitle).foregroundStyle(Theme.Palette.textPrimary)
        } else if let product = product(for: plan) {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.xs) {
                    Text(product.displayPrice)
                        .font(Theme.Typography.cardTitle.monospacedDigit())
                        .contentTransition(.numericText())
                        .foregroundStyle(Theme.Palette.textPrimary)
                    Text(period == .yearly ? "/ an" : "/ mois")
                        .font(Theme.Typography.caption)
                        .foregroundStyle(Theme.Palette.textSecondary)
                }
                let trial = entitlements.freeTrialPrefix(for: product)
                if !trial.isEmpty {
                    badge(trial.replacingOccurrences(of: ", puis ", with: ""), fill: Theme.Palette.accent, ink: .white)
                        .transition(.opacity)
                }
            }
        } else {
            Text(entitlements.isLoading ? "…" : "Indisponible pour le moment")
                .font(Theme.Typography.caption)
                .foregroundStyle(Theme.Palette.textTertiary)
        }
    }

    private func featureRow(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.s) {
            Image(systemName: "checkmark")
                .font(Theme.Typography.glyph)
                .foregroundStyle(Theme.Palette.textPrimary)
            Text(text)
                .font(Theme.Typography.caption)
                .foregroundStyle(Theme.Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// The red button that buys the chosen offer; its title follows the choice.
    private var buyRow: some View {
        HStack(spacing: Theme.Spacing.l) {
            Button {
                Task { await buy() }
            } label: {
                ZStack {
                    if entitlements.isPurchasing {
                        ProgressView().tint(.white)
                    } else {
                        Text(ctaTitle).contentTransition(.opacity)
                    }
                }
                .font(Theme.Typography.button)
                .foregroundStyle(ctaEnabled ? .white : Theme.Palette.textSecondary)
                .frame(width: 760, height: 76)
                .background(ctaEnabled ? Theme.Palette.accent : Theme.Palette.surfaceRaised, in: Capsule())
                .overlay { if !reduceMotion && ctaEnabled { PaywallSheen().clipShape(Capsule()) } }
            }
            .buttonStyle(PaywallLiftStyle())
            .focused($focus, equals: .buy)
            .disabled(!ctaEnabled || entitlements.isPurchasing)
            .animation(.easeOut(duration: 0.2), value: ctaTitle)

            if selected == .ultra, auth.plan != .ultra, let lifetime = entitlements.product(for: .ultraLifetime) {
                Button("Ou \(lifetime.displayPrice) à vie") { Task { await purchase(lifetime) } }
                    .buttonStyle(PillButtonStyle())
                    .focused($focus, equals: .lifetime)
                    .disabled(entitlements.isPurchasing)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity)
        .focusSection()
        .animation(Theme.Motion.fade, value: selected)
        .opacity(appeared ? 1 : 0)
        .animation(.easeOut(duration: 0.4).delay(0.4), value: appeared)
    }

    private var footer: some View {
        HStack(alignment: .top, spacing: Theme.Spacing.m) {
            Button("Restaurer les achats", systemImage: "arrow.clockwise") {
                Task {
                    await entitlements.restore()
                    applyPlanLocally()
                    await syncEngine.sync()
                }
            }
            .buttonStyle(PillButtonStyle())
            .focused($focus, equals: .restore)
            .disabled(entitlements.isPurchasing)

            if let err = entitlements.purchaseError {
                Text(err)
                    .font(Theme.Typography.caption)
                    .foregroundStyle(Theme.Palette.danger)
                    .lineLimit(2)
            }

            Spacer()

            // Guideline 3.1.2: renewal terms, Terms of Use and privacy policy must be visible before purchase.
            Text("""
            Abonnement à renouvellement automatique, facturé sur votre compte Apple. Il se renouvelle sauf \
            annulation au moins 24 h avant la fin de la période (Réglages → Compte).
            Conditions d’utilisation : apple.com/legal/internet-services/itunes/dev/stdeula
            Confidentialité : plaid-tv.pages.dev/privacy
            """)
                .font(Theme.Typography.caption)
                .foregroundStyle(Theme.Palette.textTertiary)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: 900, alignment: .trailing)
        }
        .focusSection()
    }

    // MARK: - Data

    private var ctaEnabled: Bool {
        if selected == .free { return true }
        if selected == auth.plan { return false }
        return product(for: selected) != nil
    }

    private var ctaTitle: String {
        if selected == auth.plan { return "Offre active" }
        if selected == .free { return "Continuer avec Free" }
        if let product = product(for: selected), !entitlements.freeTrialPrefix(for: product).isEmpty {
            return "Essayer \(Self.title(selected)) 7 jours gratuits"
        }
        return "Choisir \(Self.title(selected))"
    }

    /// How much the yearly price saves over twelve months, on the chosen offer.
    private var yearlySaving: Int? {
        let plan = selected == .free ? PlaidPlan.ultra : selected
        let ids: (PlaidProductID, PlaidProductID) = plan == .pro ? (.proMonthly, .proYearly) : (.ultraMonthly, .ultraYearly)
        guard let monthly = entitlements.product(for: ids.0), let yearly = entitlements.product(for: ids.1) else { return nil }
        return PlanPricing.savingPercent(monthly: monthly.price, yearly: yearly.price)
    }

    private func product(for plan: PlaidPlan) -> Product? {
        let id: PlaidProductID? = switch (plan, period) {
        case (.pro, .monthly): .proMonthly
        case (.pro, .yearly): .proYearly
        case (.ultra, .monthly): .ultraMonthly
        case (.ultra, .yearly): .ultraYearly
        default: nil
        }
        return id.flatMap { entitlements.product(for: $0) }
    }

    static func title(_ plan: PlaidPlan) -> String {
        switch plan {
        case .free: "Free"
        case .pro: "Pro"
        case .ultra: "Ultra"
        }
    }

    private func buy() async {
        if selected == .free || selected == auth.plan {
            dismiss()
            return
        }
        guard let product = product(for: selected) else { return }
        await purchase(product)
    }

    private func purchase(_ product: Product) async {
        if await entitlements.purchase(product) {
            applyPlanLocally()
            await syncEngine.sync()
            dismiss()
        }
    }

    private func applyPlanLocally() {
        profiles.plan = auth.plan
        extensions.plan = auth.plan
    }
}

/// Focus lifts the control, a click presses it in.
private struct PaywallLiftStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        PaywallLiftBody(configuration: configuration)
    }
}

private struct PaywallLiftBody: View {
    let configuration: ButtonStyleConfiguration
    @Environment(\.isFocused) private var isFocused
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        configuration.label
            // A focused pill that is not the chosen one still has to show where the focus is.
            .background(isFocused ? Theme.Palette.surfaceRaised : .clear, in: Capsule())
            .shadow(color: .black.opacity(isFocused ? 0.45 : 0), radius: 16, y: 8)
            .scaleEffect(Theme.Motion.scale(focused: isFocused, pressed: configuration.isPressed, reduceMotion: reduceMotion))
            .animation(Theme.Motion.focus, value: isFocused)
            .animation(Theme.Motion.press, value: configuration.isPressed)
    }
}

/// A soft light sweeping across the buy button every few seconds.
private struct PaywallSheen: View {
    @State private var phase: CGFloat = -1

    var body: some View {
        GeometryReader { geometry in
            LinearGradient(colors: [.clear, .white.opacity(0.35), .clear], startPoint: .leading, endPoint: .trailing)
                .frame(width: geometry.size.width * 0.3)
                .offset(x: phase * geometry.size.width * 1.4)
                .blendMode(.plusLighter)
        }
        .allowsHitTesting(false)
        .task {
            while !Task.isCancelled {
                phase = -0.4
                withAnimation(.easeInOut(duration: 1.2)) { phase = 1 }
                try? await Task.sleep(for: .seconds(4))
            }
        }
    }
}

/// Focus + press scale only — no white sheen overlay on the card.
private struct PlanCardButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        PlanCardButtonBody(configuration: configuration)
    }
}

private struct PlanCardButtonBody: View {
    let configuration: ButtonStyleConfiguration
    @Environment(\.isFocused) private var isFocused
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        configuration.label
            .scaleEffect(
                Theme.Motion.scale(
                    focused: isFocused,
                    pressed: configuration.isPressed,
                    focusScale: 1.04,
                    reduceMotion: reduceMotion
                )
            )
            .animation(Theme.Motion.focus, value: isFocused)
            .animation(Theme.Motion.press, value: configuration.isPressed)
            .zIndex(isFocused ? 1 : 0)
    }
}

private struct PlanCardChrome: View {
    let selected: Bool
    @Environment(\.isFocused) private var isFocused

    var body: some View {
        RoundedRectangle(cornerRadius: Theme.Radius.panel, style: .continuous)
            .fill(Theme.Palette.surface.opacity(selected ? 1 : 0.6))
            .overlay {
                RoundedRectangle(cornerRadius: Theme.Radius.panel, style: .continuous)
                    .strokeBorder(selected ? Theme.Palette.accent : Color.white.opacity(0.08), lineWidth: selected ? 3 : 1)
            }
            .shadow(color: Theme.Palette.accent.opacity(selected ? 0.4 : 0), radius: 24)
            .shadow(color: .black.opacity(isFocused ? 0.4 : 0.2), radius: isFocused ? 18 : 12, y: isFocused ? 10 : 6)
    }
}
