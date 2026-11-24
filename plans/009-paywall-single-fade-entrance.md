# 009 — Open the pricing page with one short fade

- **Status**: DONE
- **Commit**: 118953a
- **Severity**: HIGH
- **Category**: Purpose & frequency / Easing & duration
- **Estimated scope**: 2 files, ~20 lines removed, ~4 added

## Problem

The pricing page (« Offres et abonnement », ADR 0050) choreographs its opening: header, period picker, three
cards rising one after another with a bouncy spring, an icon bounce (iPhone) and a buy row held back 0.4 s
(Apple TV). The owner finds it too much. The page is a decision screen opened many times (every « plan required »
paywall): it should simply be there. The bounce and the rise draw the eye to motion instead of prices, and the
Apple TV buy button — the default focus — is invisible for 0.8 s.

iPhone, `Mobile/MobileSubscriptionPaywallView.swift`:

```swift
// :34-39 — current
ForEach(Array([PlaidPlan.ultra, .pro, .free].enumerated()), id: \.element) { index, plan in
    card(plan)
        .opacity(appeared ? 1 : 0)
        .offset(y: appeared || reduceMotion ? 0 : 24)
        .animation(.spring(duration: 0.5, bounce: 0.2).delay(0.08 * Double(index) + 0.1), value: appeared)
}
// :77 — current (header icon)
.symbolEffect(.bounce, value: appeared)
// :88-89 — current (end of `header`)
.opacity(appeared ? 1 : 0)
.animation(.easeOut(duration: 0.4), value: appeared)
// :125-126 — current (end of `periodPicker`)
.opacity(appeared ? 1 : 0)
.animation(.easeOut(duration: 0.4).delay(0.05), value: appeared)
```

Apple TV, `Sources/Features/Settings/SubscriptionPaywallView.swift`:

```swift
// :101-102 — current (end of `header`)
.opacity(appeared ? 1 : 0)
.animation(.easeOut(duration: 0.4), value: appeared)
// :141-142 — current (end of `periodPicker`)
.opacity(appeared ? 1 : 0)
.animation(.easeOut(duration: 0.4).delay(0.05), value: appeared)
// :146-152 — current (`plansRow`)
ForEach(Array(Self.plans.enumerated()), id: \.element) { index, plan in
    planCard(plan)
        .opacity(appeared ? 1 : 0)
        .offset(y: appeared || reduceMotion ? 0 : 40)
        .animation(.spring(duration: 0.55, bounce: 0.2).delay(0.1 + 0.09 * Double(index)), value: appeared)
}
// :285-286 — current (end of `buyRow`)
.opacity(appeared ? 1 : 0)
.animation(.easeOut(duration: 0.4).delay(0.4), value: appeared)
```

## Target

The whole content fades in once, together, with the app's existing fade token — no movement, no stagger, no bounce:

```swift
.opacity(appeared ? 1 : 0)
.animation(Theme.Motion.fade, value: appeared)   // timingCurve(0.16, 1, 0.3, 1, duration: 0.28), Theme.swift:153
```

Everything else stays: the sliding period highlight, the card selection spring, the unrolling benefits list,
the press scale, the CTA title crossfade and the sheen.

## Repo conventions to follow

- `Theme.Motion.fade` is the shared ease-out fade (`Sources/Design/Theme.swift:153`); it is already used on this
  page at `Sources/Features/Settings/SubscriptionPaywallView.swift:284`.
- Opacity-only motion needs no Reduce Motion branch (Reduce Motion keeps fades).

## Steps

1. iPhone `card(plan)` loop (`:34-39`): delete the three modifier lines; the loop becomes
   `ForEach([PlaidPlan.ultra, .pro, .free], id: \.self) { plan in card(plan) }`.
2. iPhone header icon (`:77`): delete `.symbolEffect(.bounce, value: appeared)`.
3. iPhone `header` (`:88-89`) and `periodPicker` (`:125-126`): delete both `.opacity`/`.animation` pairs.
4. iPhone `body`: on the `VStack(spacing: Theme.Spacing.l)` inside the `ScrollView`, after `.frame(maxWidth: .infinity)`,
   add `.opacity(appeared ? 1 : 0)` and `.animation(Theme.Motion.fade, value: appeared)`.
5. Apple TV `header` (`:101-102`), `periodPicker` (`:141-142`) and `buyRow` (`:285-286`): delete each
   `.opacity(appeared ? 1 : 0)` / `.animation(... value: appeared)` pair. Keep `.animation(Theme.Motion.fade, value: selected)` at `:284`.
6. Apple TV `plansRow` (`:146-152`): delete the three modifiers; the loop becomes `ForEach(Self.plans, id: \.self) { plan in planCard(plan) }`.
7. Apple TV `body`: on the content `VStack(alignment: .leading, spacing: Theme.Spacing.l)` after its two `.padding`
   lines, add `.opacity(appeared ? 1 : 0)` and `.animation(Theme.Motion.fade, value: appeared)`.
8. If `reduceMotion` or `index` is no longer used anywhere in a file, remove the now-unused declaration; keep it if other code uses it.

## Boundaries

- Do NOT touch selection, period, press, CTA or sheen animations.
- Do NOT change layout, copy or focus.
- If a quoted line does not match (drift since `118953a`), STOP and report.

## Verification

- **Mechanical**: `xcodegen generate`, then `xcodebuild -project Plaid.xcodeproj -scheme PlaidMobile -destination "generic/platform=iOS Simulator" build` and the same with `-scheme Plaid -destination "generic/platform=tvOS Simulator"`: both succeed.
- **Feel check** (iPhone simulator, Réglages → offers): the page appears in one quick fade (~0.3 s); nothing slides up,
  nothing bounces, the three cards and the buy button are there at the same moment. Tapping cards and periods still animates as before.
- **Done when**: `grep -n "value: appeared" ` finds exactly one match in each paywall file, and no `.delay(` remains tied to `appeared`.
