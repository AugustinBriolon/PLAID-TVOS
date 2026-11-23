# 002 — Make the ±10 s buttons interruptible and keep feedback under Reduce Motion

- **Status**: DONE (applied 2026-11-23)
- **Commit**: 14f634d
- **Severity**: MEDIUM
- **Category**: Interruptibility / accessibility
- **Estimated scope**: 1 file, ~25 lines in one private struct

## Problem

The ±10 s buttons are tapped in bursts. Their animation is a keyframe animation: every tap restarts it from zero, so the arrow jumps back mid-turn; it also lasts about 0.6 s with a visible bounce on a repeated control. With Reduce Motion the rotation is zeroed and nothing visual answers the tap.

```swift
// Mobile/MobilePlayerView.swift:262-289 — current (private struct SkipButton)
@Environment(\.accessibilityReduceMotion) private var reduceMotion
@State private var taps = 0

var body: some View {
    Button {
        taps += 1
        action()
    } label: {
        Image(systemName: symbol)
            .font(.title)
            // Keyframes replay on every tap; two `withAnimation` calls in one tap merged into no movement at all.
            .keyframeAnimator(initialValue: 0.0, trigger: taps) { content, angle in
                content.rotationEffect(.degrees(angle))
            } keyframes: { _ in
                KeyframeTrack {
                    CubicKeyframe(reduceMotion ? 0 : turn * 45, duration: 0.14)
                    SpringKeyframe(0, duration: 0.45, spring: .bouncy)
                }
            }
            .frame(width: 56, height: 56)
            .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .sensoryFeedback(.impact(weight: .light), trigger: taps)
    .accessibilityLabel(label)
}
```

## Target

A spring that the next tap retargets from wherever the arrow is. Two state changes in two separate transactions (a single transaction with both merged into no movement, which is why keyframes were used):

```swift
// target
@Environment(\.accessibilityReduceMotion) private var reduceMotion
@State private var angle: Double = 0
@State private var dimmed = false
@State private var taps = 0

var body: some View {
    Button {
        taps += 1
        action()
        if reduceMotion {
            // Reduce Motion: no movement, a brief dip in opacity still answers the tap.
            dimmed = true
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(80))
                withAnimation(.easeOut(duration: 0.2)) { dimmed = false }
            }
        } else {
            // Springs retarget from the current angle: tapping in bursts never restarts the turn from zero.
            withAnimation(.spring(duration: 0.12, bounce: 0)) { angle = turn * 30 }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(110))
                withAnimation(.spring(duration: 0.5, bounce: 0.2)) { angle = 0 }
            }
        }
    } label: {
        Image(systemName: symbol)
            .font(.title)
            .rotationEffect(.degrees(angle))
            .opacity(dimmed ? 0.5 : 1)
            .frame(width: 56, height: 56)
            .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .sensoryFeedback(.impact(weight: .light), trigger: taps)
    .accessibilityLabel(label)
}
```

Values: turn 30° (was 45°), out spring `duration: 0.12, bounce: 0`, return spring `duration: 0.5, bounce: 0.2` (Apple-style, subtle bounce).

## Repo conventions to follow

- Motion tokens live in `Sources/Design/Theme.swift` (`Theme.Motion`): `fade` = `Animation.timingCurve(0.16, 1, 0.3, 1, duration: 0.28)`, `panel` = same curve at `0.22`, `focus` = `Animation.spring(duration: 0.22, bounce: 0)`, `press` = `Animation.snappy(duration: 0.14, extraBounce: 0)`. Use a token when one fits; do not add a new curve.
- Reduce Motion is read with `@Environment(\.accessibilityReduceMotion) private var reduceMotion`; movement is dropped, opacity feedback stays.
- Exemplar of a symbol swap already in the repo: `Sources/Features/Home/BillboardView.swift`, `MyListButton`: `.contentTransition(.symbolEffect(.replace))`.
- The iPhone player's own show/hide uses `withAnimation(.easeOut(duration: 0.2))` (`Mobile/MobilePlayerView.swift`, `hideControls` / `interact`).

## Steps

1. In `Mobile/MobilePlayerView.swift`, replace the body and state of `private struct SkipButton` with the target above. Keep `symbol`, `label`, `turn`, `action` and the doc comment's first line; update the comment to say the arrow turns 30° and that Reduce Motion keeps a dip in opacity.
2. Remove the `.keyframeAnimator` block entirely.

## Boundaries

- Do NOT touch any file other than the one named in Steps.
- Do NOT change layout, structure or behaviour: motion properties only.
- Do NOT add dependencies. Do NOT edit `Plaid.xcodeproj` by hand (`project.yml` is the source of truth; no file is added here).
- UI strings stay French; code and comments stay English.
- If a step does not match the code you find (drift since the commit stamp), STOP and report instead of improvising.

## Verification

- **Mechanical**: `xcodebuild -project Plaid.xcodeproj -scheme PlaidMobile -destination "generic/platform=iOS Simulator" -derivedDataPath build/check build CODE_SIGNING_ALLOWED=NO` ends with `BUILD SUCCEEDED`.
- **Feel check**: on a real iPhone (haptics do not exist in the simulator), play a title and tap +10 s five times fast: the arrow keeps turning forward and settles once, it never snaps back to upright between taps. A single tap turns and returns in about half a second with a barely visible overshoot. Same for −10 s, counter-clockwise. With Reduce Motion on: no rotation, the glyph dims briefly, the tick is still felt.
- **Done when**: no keyframe animator is left in the struct, the app builds, and the burst test shows no snap-back.
