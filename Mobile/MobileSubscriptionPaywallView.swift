import StoreKit
import SwiftUI

/// Free / Pro / Ultra for iPhone and iPad (ADR 0050): pick a period and an offer, then one button buys it. The cards
/// arrive in a cascade, the chosen one lifts and unrolls its benefits, prices roll when the period changes, and the
/// button follows the choice. Reduce Motion keeps the fades and drops the movement.
struct MobileSubscriptionPaywallView: View {
    @Environment(AuthService.self) private var auth
    @Environment(EntitlementStore.self) private var entitlements
    @Environment(CloudSyncEngine.self) private var syncEngine
    @Environment(ProfileStore.self) private var profiles
    @Environment(ExtensionStore.self) private var extensions
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    enum BillingPeriod: String, CaseIterable, Identifiable {
        case monthly, yearly
        var id: Self { self }
        var title: String { self == .monthly ? "Mensuel" : "Annuel" }
    }

    @State private var period: BillingPeriod = .yearly
    @State private var selected: PlaidPlan = .ultra
    @State private var appeared = false
    @Namespace private var periodPill

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Theme.Spacing.l) {
                    header
                    periodPicker
                    VStack(spacing: Theme.Spacing.s) {
                        ForEach(Array([PlaidPlan.ultra, .pro, .free].enumerated()), id: \.element) { index, plan in
                            card(plan)
                                .opacity(appeared ? 1 : 0)
                                .offset(y: appeared || reduceMotion ? 0 : 24)
                                .animation(.spring(duration: 0.5, bounce: 0.2).delay(0.08 * Double(index) + 0.1), value: appeared)
                        }
                    }
                    if let error = entitlements.purchaseError {
                        Text(error).font(.footnote).foregroundStyle(Theme.Palette.danger)
                    }
                }
                .padding(.horizontal, Theme.Spacing.m)
                .padding(.bottom, Theme.Spacing.l)
                .frame(maxWidth: 620)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .safeAreaInset(edge: .bottom) { purchaseBar }
            .background(background)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } }
            }
            .sensoryFeedback(.selection, trigger: selected)
            .sensoryFeedback(.selection, trigger: period)
            .onAppear {
                if auth.plan == .ultra || auth.plan == .pro { selected = auth.plan }
                appeared = true
            }
            .task {
                auth.reportPaywallView(platform: "ios")
                if entitlements.products.isEmpty { await entitlements.loadProducts() }
            }
        }
    }

    // MARK: - Header and period

    private var header: some View {
        VStack(spacing: Theme.Spacing.xs) {
            Image(systemName: "sparkles.tv.fill")
                .font(.system(size: 44, weight: .semibold))
                .foregroundStyle(.white)
                .symbolEffect(.bounce, value: appeared)
                .padding(.bottom, Theme.Spacing.xxs)
            Text("Tout Plaid, pour tout le foyer")
                .font(.title.weight(.bold))
                .multilineTextAlignment(.center)
            Text("Profils, synchronisation et appareils suivent votre compte, sur tous vos écrans.")
                .font(.subheadline)
                .foregroundStyle(Theme.Palette.textSecondary)
                .multilineTextAlignment(.center)
        }
        .padding(.top, Theme.Spacing.m)
        .opacity(appeared ? 1 : 0)
        .animation(.easeOut(duration: 0.4), value: appeared)
    }

    /// A capsule whose highlight slides between the two periods; the yearly one shows its saving.
    private var periodPicker: some View {
        HStack(spacing: 0) {
            ForEach(BillingPeriod.allCases) { choice in
                Button {
                    withAnimation(.spring(duration: 0.35, bounce: 0.15)) { period = choice }
                } label: {
                    HStack(spacing: Theme.Spacing.xxs) {
                        Text(choice.title).font(.subheadline.weight(.semibold))
                        if choice == .yearly, let saving = yearlySaving {
                            Text("−\(saving) %")
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Theme.Palette.accent, in: Capsule())
                                .foregroundStyle(.white)
                        }
                    }
                    .foregroundStyle(period == choice ? Color.black : Theme.Palette.textPrimary)
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .background {
                        if period == choice {
                            Capsule().fill(.white).matchedGeometryEffect(id: "pill", in: periodPill)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(period == choice ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Theme.Palette.surface, in: Capsule())
        .opacity(appeared ? 1 : 0)
        .animation(.easeOut(duration: 0.4).delay(0.05), value: appeared)
    }

    // MARK: - Cards

    private func card(_ plan: PlaidPlan) -> some View {
        let isSelected = selected == plan
        let isCurrent = auth.plan == plan
        let limits = PlanLimits.forPlan(plan)
        let benefits = [
            limits.profilesLabel,
            "\(limits.appleDevicesLabel) : Apple TV, iPhone, iPad",
            limits.cloudSync ? "Synchronisation sur tous vos écrans" : "Données gardées sur cet appareil",
        ]
        return Button {
            withAnimation(.spring(duration: 0.4, bounce: 0.2)) { selected = plan }
        } label: {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                HStack(alignment: .firstTextBaseline) {
                    Text(Self.title(plan)).font(.title2.weight(.heavy))
                    if isCurrent { badge("Actuelle", fill: Theme.Palette.surfaceRaised, ink: Theme.Palette.textPrimary) }
                    else if plan == .ultra { badge("Le plus complet", fill: .white, ink: .black) }
                    Spacer()
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(isSelected ? .white : Theme.Palette.textTertiary, isSelected ? Theme.Palette.accent : .clear)
                        .contentTransition(.symbolEffect(.replace))
                }
                price(plan)
                if isSelected {
                    VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                        ForEach(Array(benefits.enumerated()), id: \.offset) { index, benefit in
                            Label(benefit, systemImage: "checkmark")
                                .font(.subheadline)
                                .foregroundStyle(Theme.Palette.textSecondary)
                                .transition(.asymmetric(
                                    insertion: .opacity.combined(with: .offset(y: reduceMotion ? 0 : 8))
                                        .animation(.easeOut(duration: 0.25).delay(0.06 * Double(index))),
                                    removal: .opacity.animation(.easeOut(duration: 0.12))))
                        }
                    }
                }
            }
            .padding(Theme.Spacing.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.Palette.surface.opacity(isSelected ? 1 : 0.6), in: RoundedRectangle(cornerRadius: Theme.Radius.panel, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Theme.Radius.panel, style: .continuous)
                    .strokeBorder(isSelected ? Theme.Palette.accent : Color.white.opacity(0.08), lineWidth: isSelected ? 2 : 1)
            }
            .shadow(color: Theme.Palette.accent.opacity(isSelected ? 0.35 : 0), radius: 18)
            .scaleEffect(isSelected || reduceMotion ? 1 : 0.97)
            .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.panel, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func badge(_ text: String, fill: Color, ink: Color) -> some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, Theme.Spacing.s)
            .padding(.vertical, 3)
            .background(fill, in: Capsule())
            .foregroundStyle(ink)
    }

    /// The price rolls from one period to the other.
    @ViewBuilder
    private func price(_ plan: PlaidPlan) -> some View {
        if plan == .free {
            Text("Gratuit").font(.title3.weight(.semibold))
        } else if let product = product(for: plan) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(product.displayPrice)
                        .font(.title3.weight(.semibold).monospacedDigit())
                        .contentTransition(.numericText())
                    Text(period == .yearly ? "/ an" : "/ mois")
                        .font(.subheadline)
                        .foregroundStyle(Theme.Palette.textSecondary)
                }
                let trial = entitlements.freeTrialPrefix(for: product)
                if !trial.isEmpty {
                    // Red as a fill under white text: red text on the dark page is too faint (ADR 0034).
                    Text(trial.replacingOccurrences(of: ", puis ", with: ""))
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Theme.Palette.accent, in: Capsule())
                        .foregroundStyle(.white)
                        .transition(.opacity)
                }
            }
        } else {
            Text(entitlements.isLoading ? "…" : "Indisponible pour le moment")
                .font(.subheadline)
                .foregroundStyle(Theme.Palette.textTertiary)
        }
    }

    // MARK: - Purchase bar

    private var purchaseBar: some View {
        VStack(spacing: Theme.Spacing.xs) {
            Button {
                Task { await buy() }
            } label: {
                ZStack {
                    if entitlements.isPurchasing {
                        ProgressView().tint(.white)
                    } else {
                        Text(ctaTitle)
                            .font(.headline)
                            .contentTransition(.opacity)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 52)
                .foregroundStyle(.white)
                .background(Theme.Palette.accent, in: Capsule())
                .overlay { if !reduceMotion && ctaEnabled { Sheen().clipShape(Capsule()) } }
            }
            .buttonStyle(PressScaleStyle())
            .disabled(!ctaEnabled || entitlements.isPurchasing)
            .opacity(ctaEnabled ? 1 : 0.5)
            .animation(.easeOut(duration: 0.2), value: ctaTitle)

            HStack(spacing: Theme.Spacing.m) {
                if selected == .ultra, auth.plan != .ultra, let lifetime = entitlements.product(for: .ultraLifetime) {
                    Button("Ou \(lifetime.displayPrice) à vie") { Task { await purchase(lifetime) } }
                }
                Button("Restaurer") {
                    Task {
                        await entitlements.restore()
                        applyPlanLocally()
                        await syncEngine.sync()
                    }
                }
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Theme.Palette.textSecondary)
            .disabled(entitlements.isPurchasing)

            Text("Renouvellement automatique sur votre compte Apple, sauf résiliation 24 h avant la fin de la période (Réglages › Compte). [Conditions](https://www.apple.com/legal/internet-services/itunes/dev/stdeula/) · [Confidentialité](https://plaid-tv.pages.dev/privacy/)")
                .font(.caption2)
                .foregroundStyle(Theme.Palette.textTertiary)
                .multilineTextAlignment(.center)
                .tint(Theme.Palette.textSecondary)
        }
        .padding(.horizontal, Theme.Spacing.m)
        .padding(.top, Theme.Spacing.s)
        .padding(.bottom, Theme.Spacing.xs)
        .frame(maxWidth: 620)
        .frame(maxWidth: .infinity)
        .background(.ultraThinMaterial)
    }

    private var ctaEnabled: Bool {
        if selected == .free { return true }
        if selected == auth.plan { return false }
        return product(for: selected) != nil
    }

    private var ctaTitle: String {
        if selected == auth.plan { return "Offre active" }
        if selected == .free { return "Continuer avec Free" }
        if let product = product(for: selected), !entitlements.freeTrialPrefix(for: product).isEmpty {
            return "Essayer 7 jours gratuits"
        }
        return "Choisir \(Self.title(selected))"
    }

    // MARK: - Data

    private var background: some View {
        ZStack {
            Theme.Palette.canvas
            RadialGradient(colors: [Theme.Palette.accent.opacity(0.22), .clear], center: .top, startRadius: 0, endRadius: 420)
        }
        .ignoresSafeArea()
    }

    /// How much the yearly price saves over twelve months, in whole percent, on the selected offer.
    private var yearlySaving: Int? {
        let plan = selected == .free ? PlaidPlan.ultra : selected
        let ids: (PlaidProductID, PlaidProductID) = plan == .pro ? (.proMonthly, .proYearly) : (.ultraMonthly, .ultraYearly)
        guard let monthly = entitlements.product(for: ids.0), let yearly = entitlements.product(for: ids.1) else { return nil }
        return Self.savingPercent(monthly: monthly.price, yearly: yearly.price)
    }

    static func savingPercent(monthly: Decimal, yearly: Decimal) -> Int? {
        let twelve = NSDecimalNumber(decimal: monthly * 12).doubleValue
        guard twelve > 0 else { return nil }
        let saving = Int(((1 - NSDecimalNumber(decimal: yearly).doubleValue / twelve) * 100).rounded())
        return saving > 0 ? saving : nil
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

/// A soft light sweeping across the purchase button every few seconds.
private struct Sheen: View {
    @State private var phase: CGFloat = -1

    var body: some View {
        GeometryReader { geometry in
            LinearGradient(colors: [.clear, .white.opacity(0.35), .clear], startPoint: .leading, endPoint: .trailing)
                .frame(width: geometry.size.width * 0.35)
                .offset(x: phase * geometry.size.width * 1.4)
                .blendMode(.plusLighter)
        }
        .allowsHitTesting(false)
        .task {
            while !Task.isCancelled {
                phase = -0.4
                withAnimation(.easeInOut(duration: 1.1)) { phase = 1 }
                try? await Task.sleep(for: .seconds(3.5))
            }
        }
    }
}

/// Shrinks a little under the finger, like a native button.
private struct PressScaleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.snappy(duration: 0.14, extraBounce: 0), value: configuration.isPressed)
    }
}
