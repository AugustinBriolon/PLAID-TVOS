# 007 — Morph the Apple TV play/pause glyph

- **Status**: DONE (applied 2026-11-23)
- **Commit**: 14f634d
- **Severity**: LOW
- **Category**: Missed opportunity / state indication
- **Estimated scope**: 1 file, 1 line

## Problem

The play state glyph in the Apple TV transport bar is replaced in one frame.

```swift
// Sources/Features/Player/PlayerView.swift:297-298 — current
Image(systemName: engine.phase == .paused && !scrubber.isActive ? "play.fill" : "pause.fill")
    .font(.system(size: 26))
```

## Target

```swift
// target
Image(systemName: engine.phase == .paused && !scrubber.isActive ? "play.fill" : "pause.fill")
    .font(.system(size: 26))
    .contentTransition(.symbolEffect(.replace))
```

## Repo conventions to follow

- Motion tokens live in `Sources/Design/Theme.swift` (`Theme.Motion`): `fade` = `Animation.timingCurve(0.16, 1, 0.3, 1, duration: 0.28)`, `panel` = same curve at `0.22`, `focus` = `Animation.spring(duration: 0.22, bounce: 0)`, `press` = `Animation.snappy(duration: 0.14, extraBounce: 0)`. Use a token when one fits; do not add a new curve.
- Reduce Motion is read with `@Environment(\.accessibilityReduceMotion) private var reduceMotion`; movement is dropped, opacity feedback stays.
- Exemplar of a symbol swap already in the repo: `Sources/Features/Home/BillboardView.swift`, `MyListButton`: `.contentTransition(.symbolEffect(.replace))`.
- The Apple TV player already animates its overlays with tokens: `Sources/Features/Player/PlayerView.swift`, `.animation(Theme.Motion.panel, value: panel)` and `.animation(overlayAnimation, value: isOverlayVisible)`.

## Steps

1. In `Sources/Features/Player/PlayerView.swift`, `bottomOverlay`, add `.contentTransition(.symbolEffect(.replace))` after `.font(.system(size: 26))` on that `Image`.

## Boundaries

- Do NOT touch any file other than the one named in Steps.
- Do NOT change layout, structure or behaviour: motion properties only.
- Do NOT add dependencies. Do NOT edit `Plaid.xcodeproj` by hand (`project.yml` is the source of truth; no file is added here).
- UI strings stay French; code and comments stay English.
- If a step does not match the code you find (drift since the commit stamp), STOP and report instead of improvising.

## Verification

- **Mechanical**: `xcodebuild -project Plaid.xcodeproj -scheme Plaid -destination "generic/platform=tvOS Simulator" -derivedDataPath build/check build-for-testing CODE_SIGNING_ALLOWED=NO` ends with `TEST BUILD SUCCEEDED`.
- **Feel check**: on an Apple TV, click to pause and resume with the controls visible: the glyph morphs. The Apple TV HD (A8) is the slow target: watch for dropped frames when the controls slide in at the same time; if it stutters there, report it instead of keeping the effect.
- **Done when**: the modifier is present and the test target builds.
