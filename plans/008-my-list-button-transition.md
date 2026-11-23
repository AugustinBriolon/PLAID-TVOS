# 008 — Make the « Ma liste » button morph, bounce and tick on both apps

- **Status**: DONE (applied 2026-11-23)
- **Commit**: 22336d1
- **Severity**: MEDIUM
- **Category**: Missed opportunity / state indication
- **Estimated scope**: 2 files, ~10 lines

## Problem

Adding a title to « Ma liste » is a deliberate, rare action that deserves a clear answer. Today:

- **iPhone** (`Mobile/MobileDetailView.swift:267-281`): the plus becomes a checkmark in one frame. No morph, no bounce,
  no haptic.

```swift
// Mobile/MobileDetailView.swift:267-281 — current
private var myListButton: some View {
    let standsAlone = !model.availability.offersPlayback && trailerURL == nil
    return Button {
        library.toggleMyList(summary, aliases: model.idAliases)
    } label: {
        Label("Ma liste", systemImage: isInMyList ? "checkmark" : "plus")
            .labelStyle(standsAlone ? AnyLabelStyle(.titleAndIcon) : AnyLabelStyle(.iconOnly))
            .frame(maxWidth: standsAlone ? .infinity : nil)
    }
    .buttonStyle(.bordered)
    .buttonBorderShape(standsAlone ? .capsule : .circle)
    .tint(Theme.Palette.textPrimary)
    .foregroundStyle(Theme.Palette.textPrimary)
}
```

- **Apple TV** (`Sources/Features/Home/BillboardView.swift:51-66`, used by the billboard and `DetailView.swift:193`):
  it declares `.contentTransition(.symbolEffect(.replace))` and a bounce, but the toggle is not inside an animation
  transaction. The bounce plays; the replace falls back to an instant swap.

```swift
// Sources/Features/Home/BillboardView.swift:56-62 — current
Button(action: action) {
    Label("Ma liste", systemImage: isInMyList ? "checkmark" : "plus")
        .contentTransition(.symbolEffect(.replace))
        // A rare, deliberate action: the one place a bounce is earned.
        .symbolEffect(.bounce, value: isInMyList)
}
```

## Target

The same answer on both apps:

1. The plus morphs into the checkmark, and back, with the system symbol replace (`.contentTransition(.symbolEffect(.replace))`),
   driven by an animation transaction: `withAnimation(.snappy(duration: 0.25, extraBounce: 0))`.
2. The symbol bounces once on the change (`.symbolEffect(.bounce, value: isInMyList)`): this is the one bounce the
   repo allows, see the comment in `BillboardView.swift`.
3. iPhone only: a haptic, `.sensoryFeedback(.success, trigger: isInMyList)` when it becomes true, `.impact(weight: .light)`
   when it becomes false.

The SF Symbols effects follow Reduce Motion by themselves; no branch is needed.

## Repo conventions to follow

- Motion tokens: `Sources/Design/Theme.swift`, `Theme.Motion` (`press` = `.snappy(duration: 0.14, extraBounce: 0)`,
  `focus` = `.spring(duration: 0.22, bounce: 0)`). The toggle uses a 0.25 s snappy: longer than a press, since a
  symbol morph needs time to read; do not add a token for one use.
- Exemplar of a symbol morph tied to a transaction: `Mobile/MobilePlayerView.swift`, the play/pause glyph
  (`.contentTransition(.symbolEffect(.replace))`).
- Haptic exemplar: `Mobile/MobilePlayerView.swift`, `SkipButton` (`.sensoryFeedback(.impact(weight: .light), trigger: taps)`).

## Steps

1. `Sources/Features/Home/BillboardView.swift`, `MyListButton`: replace `Button(action: action)` with
   `Button { withAnimation(.snappy(duration: 0.25, extraBounce: 0)) { action() } }`. Keep the label, the content
   transition, the bounce and the accessibility value.
2. `Mobile/MobileDetailView.swift`, `myListButton`:
   - wrap `library.toggleMyList(summary, aliases: model.idAliases)` in `withAnimation(.snappy(duration: 0.25, extraBounce: 0)) { … }`;
   - on the `Label`, add `.contentTransition(.symbolEffect(.replace))` and `.symbolEffect(.bounce, value: isInMyList)`;
   - on the `Button`, add
     `.sensoryFeedback(trigger: isInMyList) { _, added in added ? .success : .impact(weight: .light) }`.

## Boundaries

- Only the two files named. Do not touch the context-menu entries « Ajouter à Ma liste » (menus close at once).
- No layout change: the iPhone button stays a circle beside « Lecture », a capsule when alone.
- No new dependency. Do not edit `Plaid.xcodeproj` by hand.
- If the code differs from the excerpts (drift since 22336d1), stop and report.

## Verification

- **Mechanical**: `xcodebuild -project Plaid.xcodeproj -scheme PlaidMobile -destination "generic/platform=iOS Simulator" build CODE_SIGNING_ALLOWED=NO`
  and `xcodebuild -project Plaid.xcodeproj -scheme Plaid -destination "generic/platform=tvOS Simulator" build-for-testing CODE_SIGNING_ALLOWED=NO`
  both succeed.
- **Feel check**: on a real iPhone (haptics), open a title, tap the round plus: the plus turns into the checkmark
  with one small bounce and a « success » tick; tap again: back to plus, a light tick. Tap fast five times: no
  stuck half-drawn symbol. On Apple TV, from the billboard and a title page, click « Ma liste »: the icon morphs,
  not swaps. With Reduce Motion on, the symbol cross-fades and does not bounce.
- **Done when**: both builds pass and the morph is seen on both devices.
