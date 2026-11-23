# 50. Animated pricing pages

Date: 2026-11-23

## Status

Accepted.

## Context

- The pricing pages listed three cards, each with its own purchase button, and a segmented control for the period.
  The owner asked for something closer to a professional app's paywall (Duolingo, Apple Music), with motion, and in
  Plaid's red rather than the green « success » colour first used.

## Decision

- Choose, then buy: the period and the offer are picked first, and one button at the bottom buys the choice. Its
  title follows it (« Essayer 7 jours gratuits » when the yearly offer has the trial, « Choisir Pro », « Offre
  active »).
- Ultra yearly is chosen on opening, or the current offer.
- Motion, all interruptible springs and short fades:
  - the header fades in, then the cards arrive one after another (spring 0.5 s, small bounce);
  - the period highlight slides between Mensuel and Annuel; prices roll digit by digit;
  - the chosen card lifts, takes a red outline and glow, and unrolls its benefits line by line;
  - the button presses in under the finger and a light sweeps across it every few seconds.
- Red (`Theme.Palette.accent`) is used as a fill or outline only, under white text: red text on the dark page is
  too faint (ADR 0034).
- Reduce Motion keeps fades and drops movement.
- The yearly badge shows the real saving over twelve monthly payments, computed from the App Store prices.
- Products, prices, purchase, restore and the lifetime offer are unchanged.
- Apple TV: the same page for the remote. The focused offer is the chosen one; a click on it moves to the red buy
  button under the cards. A focused period pill shows a raised background. When the chosen offer is the current one
  the button reads « Offre active » in grey. `-plaidDebugPaywall YES` opens the page at launch in Debug builds, for
  the focus audit.
- The saving maths is shared by both apps (`PlanPricing`).

## Options considered

### Option A: choose-then-buy page with motion (chosen)

- Pros: one clear action; the motion explains what changed; matches the paywalls people know.
- Cons: one more tap than a buy button per card.

### Option B: keep the cards, add animations only

- Pros: smaller change.
- Cons: three competing buttons, no place for a sticky call to action.

## Consequences

### Positive

- The page reads as one decision and shows the trial where it applies.

### Negative

- Motion cannot be judged in a still image; it was checked in the simulator only.

## References

- [ADR 0034](0034-apple-hig-pass.md), [ADR 0039](0039-launch-offer-free-week-on-yearly.md)
