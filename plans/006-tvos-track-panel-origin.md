# 006 — Make the Apple TV track panel grow from its buttons

- **Status**: DONE (applied 2026-11-23)
- **Commit**: 14f634d
- **Severity**: LOW
- **Category**: Physicality & origin
- **Estimated scope**: 1 file, 1 line

## Problem

The track panel opens above the Audio / Sous-titres buttons with a plain fade: nothing says where it comes from.

```swift
// Sources/Features/Player/PlayerView.swift:77-83 — current
if panel != nil {
    TrackPanelView(engine: engine, focus: $focus) { interact() }
        .padding(.leading, Theme.Spacing.gutter)
        .padding(.bottom, Self.controlsBandHeight + Theme.Spacing.m)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        .transition(.opacity)
}
```

## Target

```swift
// target
.transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.97, anchor: .bottomLeading)))
```

Scale 0.97 (never from 0), anchored bottom-leading where the buttons are. The existing `.animation(Theme.Motion.panel, value: panel)` (0.22 s, curve `0.16, 1, 0.3, 1`) drives it; do not add another animation. `reduceMotion` already exists in `PlayerView`.

## Repo conventions to follow

- Motion tokens live in `Sources/Design/Theme.swift` (`Theme.Motion`): `fade` = `Animation.timingCurve(0.16, 1, 0.3, 1, duration: 0.28)`, `panel` = same curve at `0.22`, `focus` = `Animation.spring(duration: 0.22, bounce: 0)`, `press` = `Animation.snappy(duration: 0.14, extraBounce: 0)`. Use a token when one fits; do not add a new curve.
- Reduce Motion is read with `@Environment(\.accessibilityReduceMotion) private var reduceMotion`; movement is dropped, opacity feedback stays.
- Exemplar of a symbol swap already in the repo: `Sources/Features/Home/BillboardView.swift`, `MyListButton`: `.contentTransition(.symbolEffect(.replace))`.
- The Apple TV player already animates its overlays with tokens: `Sources/Features/Player/PlayerView.swift`, `.animation(Theme.Motion.panel, value: panel)` and `.animation(overlayAnimation, value: isOverlayVisible)`.

## Steps

1. In `Sources/Features/Player/PlayerView.swift`, replace `.transition(.opacity)` on `TrackPanelView` with the target line.

## Boundaries

- Do NOT touch any file other than the one named in Steps.
- Do NOT change layout, structure or behaviour: motion properties only.
- Do NOT add dependencies. Do NOT edit `Plaid.xcodeproj` by hand (`project.yml` is the source of truth; no file is added here).
- UI strings stay French; code and comments stay English.
- If a step does not match the code you find (drift since the commit stamp), STOP and report instead of improvising.

## Verification

- **Mechanical**: `xcodebuild -project Plaid.xcodeproj -scheme Plaid -destination "generic/platform=tvOS Simulator" -derivedDataPath build/check build-for-testing CODE_SIGNING_ALLOWED=NO` ends with `TEST BUILD SUCCEEDED`.
- **Feel check**: on an Apple TV, open the panel with Audio, close it with Menu, several times and fast: it grows slightly out of the bottom-left corner and shrinks back, never jumps. Focus must land in the panel exactly as before (run the focus route `testRoute4bPlayerTracks` of `UITests/` if a device is at hand). With Reduce Motion on: fade only.
- **Done when**: the transition is replaced, the test target builds, the panel still takes focus.
