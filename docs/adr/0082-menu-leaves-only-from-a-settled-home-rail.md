# 82. Menu leaves the app only from a settled rail on Accueil

Date: 2026-12-08

## Status

Accepted. Amends the rail's Menu rule of [ADR 0061](0061-siri-search-and-rail-menu.md) and [ADR 0032](0032-focus-audit-with-a-scripted-remote.md).

## Context

- The owner reports that Menu sometimes sends the viewer to the Apple TV home screen too fast. Leaving is the one
  irreversible Menu outcome: once suspended, tvOS may terminate a memory-heavy app (libVLC), so the viewer comes back
  to a cold start.
- The chain was: pushed screen → Menu goes back → Menu opens the rail → Menu leaves. Every step is right on its own,
  but presses land 150–350 ms apart in a double press, and a press that arrives while a transition is on screen is
  read in the new context. Two impatient presses on a page root, or a pop followed by a reflex burst, left the app.
- ADR 0012 rejected « a second Menu within 1.5 s leaves »: a hidden timing rule that makes leaving easier. This is the
  opposite rule: timing only ever keeps the viewer in.

## Decision

`RailMenuAction.resolve` decides what Menu does while the rail holds the focus:

| Rail reached with | Rail stood ≥ 0.7 s | Destination | Menu |
|---|---|---|---|
| an arrow | any | any | back to the page (ADR 0061) |
| Menu | no | any | swallowed |
| Menu | yes | not Accueil | rail moves to Accueil, the delay starts again |
| Menu | yes | Accueil | system meaning: leave the app |

0.7 s is above a double press (150–350 ms) and above the time to see the rail open and decide (visual reaction
~250 ms + the press). The rail animation itself takes 0.22 s. Only the exit is guarded: going back and opening the
rail stay instant.

## Options considered

### Option A — settle delay on the exit, exit from Accueil only (chosen)
- Pros: a burst can never leave; one predictable way out, as in the major streaming apps (back goes home first).
- Cons: one more press to leave from a destination other than Accueil.

### Option B — settle delay only
- Pros: smallest change.
- Cons: leaving from Films or Réglages stays two presses from the page, still easy to reach by accident.

### Option C — confirmation dialog before leaving
- Pros: impossible to leave by accident.
- Cons: against the tvOS convention that Menu at the top level leaves; an extra screen every time.

## Consequences

### Positive
- Proven on the tvOS simulator by `testRoute20MenuBurstStaysInTheApp` (UITests): six presses 250 ms apart from a
  title page keep the app in the foreground; from Films, three settled presses go rail → Accueil → out.

### Negative
- A viewer who presses Menu repeatedly and quickly to leave needs to pause once on Accueil.

### Neutral
- The delay is one constant (`RailMenuAction.settleDelay`); tune it from real presses if 0.7 s feels slow.

## References
- [DESIGN.md](../../DESIGN.md) — icon rail
- Apple HIG, tvOS remotes: Menu/Back returns to the previous level and, at the top level, to the Home screen.
