# 34. Apple HIG pass: readable icons, type and labels

Date: 2026-11-22

## Status

Accepted.

## Context

- The owner found icons hard to read and asked for both apps to be checked against the
  [Human Interface Guidelines](https://developer.apple.com/design/human-interface-guidelines).
- The audit used the text of 19 HIG pages, Apple TV and iPhone screenshots, computed WCAG contrast and a scan of
  the sources.
- Measured before the pass (text needs 4.5:1):

  | Ink | Canvas | Surface | Raised surface |
  |---|---|---|---|
  | Brand red | 3.84 | 3.12 | 2.39 |
  | Tertiary text, white 48 % | 4.98 | 4.61 | 3.98 |

- The rail's resting glyphs (white 48 %, 24 pt outlines) measured 2.85:1 over artwork, in 48 pt targets where tvOS
  asks for 56 pt at least and 66 pt by default.
- "Déconnexion" on Apple TV erased the household's local data in one click.
- Accueil, Films and Séries opened with nothing focused: Menu then left the app at the first press.

## Decision

| HIG rule | What we do | Where |
|---|---|---|
| Confirm uncommon destructive actions | Sign-out asks, with Annuler focused | `SettingsView` |
| 4.5:1 for text, readable glyphs | Brand red is a fill; red ink is `danger`; controls are white | `Theme.Palette`, iPhone app tint |
| Increase Contrast | The quiet inks and `danger` follow the system setting | `Theme.Palette.adaptive` |
| 56 pt minimum, 66 pt default on tvOS | Rail targets 66 pt, glyphs 30 pt, white 80 % at rest | `Theme.Rail`, `NavRail` |
| Filled symbols, familiar metaphors | Filled set; `play.tv.fill` for Séries, `bookmark.fill` for Ma liste | `AppTab` |
| 23 pt smallest text on tvOS | Every text token is at least 23 pt; a glyph carrying meaning is at least 20 pt | `Theme.Typography` |
| Dynamic Type on iOS | Text styles or `@ScaledMetric`; shapes grow with their label | `Mobile/` |
| A label for every control | Setting rows read title and value, the player surface reads Lecture or Pause, avatars have French names | features, `Profile` |
| Always show where focus is | A catalog that finishes loading focuses its main button | `HomeView` |

The measurable rules (contrast, rail geometry, type sizes, symbols that exist, avatar names) are unit tests.

## Options considered

### Option A: fix the tokens and the custom components (chosen)

- Pros: the whole app follows from a few tokens, and the visual identity stays.
- Cons: custom components do not inherit what Apple improves in its own.

### Option B: move to system components (tab bar, player, focus effects)

- Pros: most rules come for free.
- Cons: reverts ADR 0010 and ADR 0007, and the system player cannot open the MKV, DTS and PGS files extensions return.

### Option C: only enlarge and brighten the rail

- Pros: smallest diff for the reported problem.
- Cons: leaves red text at 2.39:1, unlabelled controls and the one-click sign-out.

## Consequences

### Positive

- Every text ink reads at 4.76:1 or more on the app's three surfaces, and the resting rail glyph at 9.55:1 or more
  under its scrim on white artwork.
- A token change that breaks one of the measured rules fails the test suite.

### Negative

- Bigger badges and glyphs leave less room for long names, which truncate sooner.
- The audit did not include a VoiceOver listening session.
- Known gap found by the pass and not fixed by it: "right" from the rail is refused when the page has no control at
  that height (Accueil's first icons, a title page). Menu then leaves the app, as it does anywhere in the rail.

### Neutral: deliberate deviations

- Custom icon rail and focus effects instead of the system tab bar (ADR 0010).
- The rail sits inside the 80 pt side margin: it must end before the system search keyboard, which starts at 80 pt,
  or "down" from the keyboard lands on an icon.
- libVLC player instead of the system player (ADR 0007).
- Dark appearance only.
- Password sign-in, without Sign in with Apple or passkeys.
- Text on tvOS does not scale: fixed sizes at or above the 23 pt minimum.
- The "Plaid" wordmark stays red: the contrast rule exempts logos.

## References

- [Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility),
  [Typography](https://developer.apple.com/design/human-interface-guidelines/typography),
  [Layout](https://developer.apple.com/design/human-interface-guidelines/layout),
  [Tab bars](https://developer.apple.com/design/human-interface-guidelines/tab-bars)
- [ADR 0007](0007-libvlc-playback-engine.md), [ADR 0032](0032-focus-audit-with-a-scripted-remote.md)
