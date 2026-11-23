# 005 — Fade the Apple TV track buttons when a seek starts

- **Status**: DONE (applied 2026-11-23)
- **Commit**: 14f634d
- **Severity**: MEDIUM
- **Category**: Missed opportunity / jarring change
- **Estimated scope**: 1 file, 1 line

## Problem

When the viewer starts seeking, the Audio and Sous-titres buttons vanish in one frame: their opacity depends on `scrubber.isActive`, and no animation is attached to that value.

```swift
// Sources/Features/Player/PlayerView.swift:307-322 — current
HStack(spacing: Theme.Spacing.m) {
    Button("Audio", systemImage: "speaker.wave.2") { openPanel(.audio) }
    …
}
.focusSection()
.opacity(scrubber.isActive ? 0 : 1)
```

## Target

```swift
// target
.focusSection()
.opacity(scrubber.isActive ? 0 : 1)
.animation(Theme.Motion.panel, value: scrubber.isActive)
```

`Theme.Motion.panel` is `Animation.timingCurve(0.16, 1, 0.3, 1, duration: 0.22)`. Opacity only.

## Repo conventions to follow

- Motion tokens live in `Sources/Design/Theme.swift` (`Theme.Motion`): `fade` = `Animation.timingCurve(0.16, 1, 0.3, 1, duration: 0.28)`, `panel` = same curve at `0.22`, `focus` = `Animation.spring(duration: 0.22, bounce: 0)`, `press` = `Animation.snappy(duration: 0.14, extraBounce: 0)`. Use a token when one fits; do not add a new curve.
- Reduce Motion is read with `@Environment(\.accessibilityReduceMotion) private var reduceMotion`; movement is dropped, opacity feedback stays.
- Exemplar of a symbol swap already in the repo: `Sources/Features/Home/BillboardView.swift`, `MyListButton`: `.contentTransition(.symbolEffect(.replace))`.
- The Apple TV player already animates its overlays with tokens: `Sources/Features/Player/PlayerView.swift`, `.animation(Theme.Motion.panel, value: panel)` and `.animation(overlayAnimation, value: isOverlayVisible)`.

## Steps

1. In `Sources/Features/Player/PlayerView.swift`, `bottomOverlay`, add `.animation(Theme.Motion.panel, value: scrubber.isActive)` right after `.opacity(scrubber.isActive ? 0 : 1)`.

## Boundaries

- Do NOT touch any file other than the one named in Steps.
- Do NOT change layout, structure or behaviour: motion properties only.
- Do NOT add dependencies. Do NOT edit `Plaid.xcodeproj` by hand (`project.yml` is the source of truth; no file is added here).
- UI strings stay French; code and comments stay English.
- If a step does not match the code you find (drift since the commit stamp), STOP and report instead of improvising.

## Verification

- **Mechanical**: `xcodebuild -project Plaid.xcodeproj -scheme Plaid -destination "generic/platform=tvOS Simulator" -derivedDataPath build/check build-for-testing CODE_SIGNING_ALLOWED=NO` ends with `TEST BUILD SUCCEEDED`.
- **Feel check**: on an Apple TV, play a title, press down to show the controls, then press right to seek: the two buttons fade out over about a fifth of a second; press Menu to cancel the seek: they fade back in. They must never be focusable while invisible (unchanged behaviour: check that down from the scrub bar does nothing while seeking).
- **Done when**: the modifier is present and the test target builds.
