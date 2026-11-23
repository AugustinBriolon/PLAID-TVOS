import StoreKit
import SwiftUI

/// Touch Free / Pro / Ultra comparison and purchase for iPhone and iPad.
struct MobileSubscriptionPaywallView: View {
    @Environment(AuthService.self) private var auth
    @Environment(EntitlementStore.self) private var entitlements
    @Environment(CloudSyncEngine.self) private var syncEngine
    @Environment(ProfileStore.self) private var profiles
    @Environment(ExtensionStore.self) private var extensions
    @Environment(\.dismiss) private var dismiss

    private enum BillingPeriod: String, CaseIterable, Identifiable {
        case monthly, yearly
        var id: Self { self }
        var title: String {
            switch self {
            case .monthly: "Mensuel"
            case .yearly: "Annuel"
            }
        }
    }

    @State private var period: BillingPeriod = .monthly

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.l) {
                    Text("Choisissez votre Plaid")
                        .font(.largeTitle.weight(.bold))
                    Text("Une offre pour le foyer entier — profils et sync suivent le compte, sur tous vos écrans.")
                        .font(.body)
                        .foregroundStyle(Theme.Palette.textSecondary)

                    Picker("Période", selection: $period) {
                        ForEach(BillingPeriod.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)

                    Text("Offre actuelle : \(planTitle(auth.plan))")
                        .font(.footnote)
                        .foregroundStyle(Theme.Palette.textTertiary)

                    planCard(.free, product: nil, recommended: false)
                    planCard(.pro, product: product(for: .pro), recommended: auth.plan == .free)
                    planCard(.ultra, product: product(for: .ultra), recommended: auth.plan == .pro)

                    Button("Restaurer les achats") {
                        Task {
                            await entitlements.restore()
                            applyPlanLocally()
                            await syncEngine.sync()
                        }
                    }
                    .disabled(entitlements.isPurchasing)

                    if entitlements.isLoading || entitlements.isPurchasing {
                        ProgressView()
                    }
                    if let err = entitlements.purchaseError {
                        Text(err).font(.footnote).foregroundStyle(Theme.Palette.danger)
                    }

                    Text("""
                    Abonnement à renouvellement automatique, facturé sur votre compte Apple. Il se renouvelle sauf \
                    annulation au moins 24 h avant la fin de la période (Réglages → Compte).
                    Conditions d’utilisation : apple.com/legal/internet-services/itunes/dev/stdeula
                    Confidentialité : plaid-tv.pages.dev/privacy
                    """)
                    .font(.caption2)
                    .foregroundStyle(Theme.Palette.textTertiary)
                }
                .padding(Theme.Spacing.l)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .background(Theme.Palette.canvas.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { dismiss() }
                }
            }
            .task {
                auth.reportPaywallView(platform: "ios")
                if entitlements.products.isEmpty {
                    await entitlements.loadProducts()
                }
            }
        }
    }

    private func planCard(_ plan: PlaidPlan, product: Product?, recommended: Bool) -> some View {
        let limits = PlanLimits.forPlan(plan)
        let isCurrent = auth.plan == plan
        let unavailablePaid = plan != .free && product == nil && !entitlements.isLoading
        return Button {
            Task { await select(plan: plan, product: product) }
        } label: {
            VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                HStack {
                    Text(planTitle(plan)).font(.title3.weight(.bold))
                    Spacer()
                    if recommended {
                        Text("Recommandé")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, Theme.Spacing.s)
                            .padding(.vertical, 4)
                            .background(Theme.Palette.match, in: Capsule())
                            .foregroundStyle(.black)
                    } else if isCurrent {
                        Text("Actuel")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, Theme.Spacing.s)
                            .padding(.vertical, 4)
                            .background(Theme.Palette.surfaceRaised, in: Capsule())
                    }
                }
                Text(priceLabel(plan: plan, product: product))
                    .font(.headline.monospacedDigit())
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    Label(limits.profilesLabel, systemImage: "checkmark")
                    Label("\(limits.appleDevicesLabel) : Apple TV, iPhone, iPad", systemImage: "checkmark")
                    Label(limits.cloudSync ? "Sync cloud foyer" : "Données locales uniquement", systemImage: "checkmark")
                }
                .font(.subheadline)
                .foregroundStyle(Theme.Palette.textSecondary)
                .labelStyle(.titleAndIcon)

                Text(ctaTitle(plan: plan, isCurrent: isCurrent, unavailable: unavailablePaid))
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, Theme.Spacing.s)
                    .foregroundStyle(isCurrent || plan == .free ? Theme.Palette.textSecondary : .black)
                    .background(
                        isCurrent || plan == .free ? Theme.Palette.surfaceRaised : Color.white,
                        in: RoundedRectangle(cornerRadius: Theme.Radius.button, style: .continuous)
                    )

                if plan == .ultra, let lifetime = entitlements.product(for: .ultraLifetime), auth.plan != .ultra {
                    Text("ou \(lifetime.displayPrice) à vie")
                        .font(.caption)
                        .foregroundStyle(Theme.Palette.textTertiary)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(Theme.Spacing.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.Palette.surface.opacity(0.85), in: RoundedRectangle(cornerRadius: Theme.Radius.panel, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Theme.Radius.panel, style: .continuous)
                    .strokeBorder(Color.white.opacity(recommended || plan == .ultra ? 0.18 : 0.08))
            }
        }
        .buttonStyle(.plain)
        .disabled(unavailablePaid || entitlements.isPurchasing)
        .opacity(unavailablePaid ? 0.55 : 1)
    }

    private func product(for plan: PlaidPlan) -> Product? {
        let id: PlaidProductID? = switch (plan, period) {
        case (.pro, .monthly): .proMonthly
        case (.pro, .yearly): .proYearly
        case (.ultra, .monthly): .ultraMonthly
        case (.ultra, .yearly): .ultraYearly
        default: nil
        }
        guard let id else { return nil }
        return entitlements.product(for: id)
    }

    private func priceLabel(plan: PlaidPlan, product: Product?) -> String {
        switch plan {
        case .free:
            return "Gratuit"
        case .pro, .ultra:
            if let product {
                return entitlements.freeTrialPrefix(for: product) + (period == .yearly ? "\(product.displayPrice) / an" : "\(product.displayPrice) / mois")
            }
            return "—"
        }
    }

    private func planTitle(_ plan: PlaidPlan) -> String {
        switch plan {
        case .free: return "Free"
        case .pro: return "Pro"
        case .ultra: return "Ultra"
        }
    }

    private func ctaTitle(plan: PlaidPlan, isCurrent: Bool, unavailable: Bool) -> String {
        if isCurrent { return "Offre active" }
        if unavailable { return "Bientôt" }
        switch plan {
        case .free: return "Continuer en Free"
        case .pro, .ultra: return "Choisir \(planTitle(plan))"
        }
    }

    private func select(plan: PlaidPlan, product: Product?) async {
        if plan == .free || plan == auth.plan {
            dismiss()
            return
        }
        guard let product else { return }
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
