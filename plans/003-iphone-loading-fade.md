# 003 — Fade the iPhone player's loading spinner in and out

- **Status**: DONE (applied 2026-11-23)
- **Commit**: 14f634d
- **Severity**: MEDIUM
- **Category**: Missed opportunity / jarring change
- **Estimated scope**: 1 file, ~4 lines

## Problem

The spinner shown while a source is searched and while the video opens appears and disappears in one frame, and the hand-over from "searching" to "opening" blinks.

```swift
// Mobile/MobilePlayerView.swift:31-34 — current
if controller.engine.phase == .opening {
    ProgressView().controlSize(.large).tint(.white)
        .allowsHitTesting(false)
}
```
```swift
// Mobile/MobilePlayerView.swift:37-39 — current (source still being searched)
} else {
    // The source is still being searched: the player is already there, closing it cancels the search.
    ProgressView().controlSize(.large).tint(.white)
```

## Target

Both spinners fade with `.transition(.opacity)`, driven by one animation on the enclosing `ZStack`:

```swift
// target, both spinners
ProgressView().controlSize(.large).tint(.white)
    .transition(.opacity)
```
```swift
// target, on the ZStack that holds them (the root ZStack of `body`), next to the existing modifiers
.animation(.easeOut(duration: 0.2), value: controller?.engine.phase == .opening)
.animation(.easeOut(duration: 0.2), value: controller == nil)
```

Opacity only, 200 ms ease-out: nothing moves, so Reduce Motion needs no branch.

## Repo conventions to follow

- Motion tokens live in `Sources/Design/Theme.swift` (`Theme.Motion`): `fade` = `Animation.timingCurve(0.16, 1, 0.3, 1, duration: 0.28)`, `panel` = same curve at `0.22`, `focus` = `Animation.spring(duration: 0.22, bounce: 0)`, `press` = `Animation.snappy(duration: 0.14, extraBounce: 0)`. Use a token when one fits; do not add a new curve.
- Reduce Motion is read with `@Environment(\.accessibilityReduceMotion) private var reduceMotion`; movement is dropped, opacity feedback stays.
- Exemplar of a symbol swap already in the repo: `Sources/Features/Home/BillboardView.swift`, `MyListButton`: `.contentTransition(.symbolEffect(.replace))`.
- The iPhone player's own show/hide uses `withAnimation(.easeOut(duration: 0.2))` (`Mobile/MobilePlayerView.swift`, `hideControls` / `interact`).

## Steps

1. In `Mobile/MobilePlayerView.swift` `body`, add `.transition(.opacity)` to the `ProgressView` in the `phase == .opening` branch (keep `.allowsHitTesting(false)`).
2. Add `.transition(.opacity)` to the `ProgressView` in the `else` (searching) branch.
3. On the root `ZStack` of `body`, before `.persistentSystemOverlays(.hidden)`, add the two `.animation` lines from Target. `controller` is `PlayerController?` and `PlayerController` is a class: compare `controller == nil` only.

## Boundaries

- Do NOT touch any file other than the one named in Steps.
- Do NOT change layout, structure or behaviour: motion properties only.
- Do NOT add dependencies. Do NOT edit `Plaid.xcodeproj` by hand (`project.yml` is the source of truth; no file is added here).
- UI strings stay French; code and comments stay English.
- If a step does not match the code you find (drift since the commit stamp), STOP and report instead of improvising.

## Verification

- **Mechanical**: `xcodebuild -project Plaid.xcodeproj -scheme PlaidMobile -destination "generic/platform=iOS Simulator" -derivedDataPath build/check build CODE_SIGNING_ALLOWED=NO` ends with `BUILD SUCCEEDED`.
- **Feel check**: launch a title from its page: the player opens black with the spinner, the spinner fades out as the picture appears, with no blink between searching and opening. Record the screen and step frame by frame: the spinner's opacity changes over several frames.
- **Done when**: both spinners carry `.transition(.opacity)`, the two `.animation` modifiers exist, the app builds.
