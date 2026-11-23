# 004 — Bring « Épisode suivant » in instead of popping it

- **Status**: DONE (applied 2026-11-23)
- **Commit**: 14f634d
- **Severity**: MEDIUM
- **Category**: Missed opportunity / layout jump
- **Estimated scope**: 1 file, ~3 lines

## Problem

In the last minute of an episode the button appears in one frame above the timeline and pushes it.

```swift
// Mobile/MobilePlayerView.swift:163-173 — current
VStack(spacing: Theme.Spacing.s) {
    if controller.showsNextEpisode, let next = controller.nextEpisode {
        Button("Épisode suivant · \(next.code)", systemImage: "forward.end.fill") {
            controller.playNextEpisode()
            interact()
        }
        .buttonStyle(.borderedProminent)
        .foregroundStyle(Theme.Palette.canvas)
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
    timeline(engine)
}
```

## Target

```swift
// target: on the Button, after .frame(...)
.transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .trailing)))
```
```swift
// target: on the VStack
.animation(Theme.Motion.fade, value: controller.showsNextEpisode)
```

`Theme.Motion.fade` is `Animation.timingCurve(0.16, 1, 0.3, 1, duration: 0.28)`: a strong ease-out under 300 ms.

## Repo conventions to follow

- Motion tokens live in `Sources/Design/Theme.swift` (`Theme.Motion`): `fade` = `Animation.timingCurve(0.16, 1, 0.3, 1, duration: 0.28)`, `panel` = same curve at `0.22`, `focus` = `Animation.spring(duration: 0.22, bounce: 0)`, `press` = `Animation.snappy(duration: 0.14, extraBounce: 0)`. Use a token when one fits; do not add a new curve.
- Reduce Motion is read with `@Environment(\.accessibilityReduceMotion) private var reduceMotion`; movement is dropped, opacity feedback stays.
- Exemplar of a symbol swap already in the repo: `Sources/Features/Home/BillboardView.swift`, `MyListButton`: `.contentTransition(.symbolEffect(.replace))`.
- The iPhone player's own show/hide uses `withAnimation(.easeOut(duration: 0.2))` (`Mobile/MobilePlayerView.swift`, `hideControls` / `interact`).

## Steps

1. In `Mobile/MobilePlayerView.swift`, add `@Environment(\.accessibilityReduceMotion) private var reduceMotion` to `struct MobilePlayerView` (it has none today; `SkipButton` has its own).
2. In `bottomBar(_:engine:)`, add the `.transition` line on the button and the `.animation` line on the `VStack`.

## Boundaries

- Do NOT touch any file other than the one named in Steps.
- Do NOT change layout, structure or behaviour: motion properties only.
- Do NOT add dependencies. Do NOT edit `Plaid.xcodeproj` by hand (`project.yml` is the source of truth; no file is added here).
- UI strings stay French; code and comments stay English.
- If a step does not match the code you find (drift since the commit stamp), STOP and report instead of improvising.

## Verification

- **Mechanical**: `xcodebuild -project Plaid.xcodeproj -scheme PlaidMobile -destination "generic/platform=iOS Simulator" -derivedDataPath build/check build CODE_SIGNING_ALLOWED=NO` ends with `BUILD SUCCEEDED`.
- **Feel check**: play an episode that has a next one and seek to its last minute: the button slides in from the right while fading, the timeline moves down smoothly instead of jumping. With Reduce Motion on, it only fades.
- **Done when**: transition and animation are present, the app builds, no jump of the timeline on device.
