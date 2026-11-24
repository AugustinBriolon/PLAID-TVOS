# Animation plans: iPhone and Apple TV player

Written by an audit of the player's motion at commit `14f634d`. Each plan is self-contained: file, current code, exact values, steps, verification. All seven were applied on 2026-11-23; feel checks on device remain for the owner.

| # | Plan | App | Severity | Status |
|---|---|---|---|---|
| 001 | [Morph the iPhone play/pause glyph](001-iphone-play-pause-symbol.md) | iPhone | HIGH | DONE |
| 002 | [±10 s buttons: interruptible, feedback under Reduce Motion](002-iphone-skip-buttons-interruptible.md) | iPhone | MEDIUM | DONE |
| 003 | [Fade the loading spinner](003-iphone-loading-fade.md) | iPhone | MEDIUM | DONE |
| 004 | [Bring « Épisode suivant » in](004-iphone-next-episode-entrance.md) | iPhone | MEDIUM | DONE |
| 005 | [Fade the track buttons when a seek starts](005-tvos-track-buttons-fade.md) | Apple TV | MEDIUM | DONE |
| 006 | [Track panel grows from its buttons](006-tvos-track-panel-origin.md) | Apple TV | LOW | DONE |
| 007 | [Morph the Apple TV play/pause glyph](007-tvos-play-pause-symbol.md) | Apple TV | LOW | DONE |
| 008 | [« Ma liste » button morphs, bounces and ticks](008-my-list-button-transition.md) | Both | MEDIUM | DONE |
| 009 | [Open the pricing page with one short fade](009-paywall-single-fade-entrance.md) | Both | HIGH | DONE |

Plan 002 covers two audit findings (restart on every tap, no feedback under Reduce Motion): same struct, same fix.

## Order

1. 001, 002, 003, 004: all in `Mobile/MobilePlayerView.swift`. Apply one after the other in this order, building after each; 004 adds the `reduceMotion` environment value to `MobilePlayerView`.
2. 005, 006, 007: all in `Sources/Features/Player/PlayerView.swift`, independent of the iPhone plans and of each other.

## Not planned (additive ideas from the audit)

- Press feedback (scale 0.97, 160 ms ease-out) on the iPhone player's play/pause and close buttons.
- Double tap on the sides of the picture for ±10 s on iPhone: a feature, not a motion fix.
- A short glide of the seek preview on Apple TV: to be judged by eye first.
