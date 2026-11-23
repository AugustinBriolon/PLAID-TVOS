# 001 — Morph the iPhone play/pause glyph instead of swapping it

- **Status**: DONE (applied 2026-11-23)
- **Commit**: 14f634d
- **Severity**: HIGH
- **Category**: Missed opportunity / state indication
- **Estimated scope**: 1 file, 1 line

## Problem

The central transport button is the most used control of the iPhone player. Its glyph is replaced in one frame, so the state change reads as a flicker.

```swift
// Mobile/MobilePlayerView.swift:148 — current
Image(systemName: engine.phase == .paused ? "play.fill" : "pause.fill")
    .font(.system(size: playGlyph))
    .frame(minWidth: 64, minHeight: 64)
    .contentShape(Rectangle())
```

## Target

```swift
// target
Image(systemName: engine.phase == .paused ? "play.fill" : "pause.fill")
    .font(.system(size: playGlyph))
    .contentTransition(.symbolEffect(.replace))
    .frame(minWidth: 64, minHeight: 64)
    .contentShape(Rectangle())
```

No bounce, no scale: the system replace effect only. It is interruptible and already honours Reduce Motion.

## Repo conventions to follow

- Motion tokens live in `Sources/Design/Theme.swift` (`Theme.Motion`): `fade` = `Animation.timingCurve(0.16, 1, 0.3, 1, duration: 0.28)`, `panel` = same curve at `0.22`, `focus` = `Animation.spring(duration: 0.22, bounce: 0)`, `press` = `Animation.snappy(duration: 0.14, extraBounce: 0)`. Use a token when one fits; do not add a new curve.
- Reduce Motion is read with `@Environment(\.accessibilityReduceMotion) private var reduceMotion`; movement is dropped, opacity feedback stays.
- Exemplar of a symbol swap already in the repo: `Sources/Features/Home/BillboardView.swift`, `MyListButton`: `.contentTransition(.symbolEffect(.replace))`.
- The iPhone player's own show/hide uses `withAnimation(.easeOut(duration: 0.2))` (`Mobile/MobilePlayerView.swift`, `hideControls` / `interact`).

## Steps

1. In `Mobile/MobilePlayerView.swift`, inside `transport(_:)`, add `.contentTransition(.symbolEffect(.replace))` on the play/pause `Image`, right after `.font(.system(size: playGlyph))`.

## Boundaries

- Do NOT touch any file other than the one named in Steps.
- Do NOT change layout, structure or behaviour: motion properties only.
- Do NOT add dependencies. Do NOT edit `Plaid.xcodeproj` by hand (`project.yml` is the source of truth; no file is added here).
- UI strings stay French; code and comments stay English.
- If a step does not match the code you find (drift since the commit stamp), STOP and report instead of improvising.

## Verification

- **Mechanical**: `xcodebuild -project Plaid.xcodeproj -scheme PlaidMobile -destination "generic/platform=iOS Simulator" -derivedDataPath build/check build CODE_SIGNING_ALLOWED=NO` ends with `BUILD SUCCEEDED`.
- **Feel check**: on an iPhone or the simulator, play any title, tap play/pause several times: the glyph morphs, never blinks; tapping fast never leaves a half-drawn glyph. With Settings → Accessibility → Motion → Reduce Motion on, the glyph cross-fades.
- **Done when**: the modifier is present, the app builds, and the glyph morphs on device.
