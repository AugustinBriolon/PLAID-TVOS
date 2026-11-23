# 42. Brand cards show the logo whole

Date: 2026-11-23

## Status

Accepted.

## Context

- The "Plateformes de streaming" and "Studios" rows drew every brand the same way: a dark card with a tinted glow,
  the platform's square icon small in the middle, or the studio's logo on a white plate inside the card.
- The platform icon filled a third of the card and its name was not shown: a red "N" alone does not say Netflix to
  everyone.
- The studio plate was a card inside a card, with edges a few points apart.
- On the iPhone two and a half cards fitted on the screen.

## Decision

- A platform shows its official icon whole, the size of the tile, with its name below, the way an app icon reads.
  On Apple TV the name sits outside the button, so the focus ring and the scale stay on the icon.
- A studio or a network shows its logo on a light tile (`Theme.Palette.brandTile`) with a margin, and no name: the
  logo is the name. Many of these logos are black on transparent, so a dark tile cannot carry them.
- The glow in the brand's colour is dropped. `BrandHubCard` and `BrandLogo` are shared by both apps; the iPhone
  sizes them for touch.

## Options considered

### Option A: whole icons, light studio tiles (chosen)

- Pros: nothing floats in empty space; five platforms fit on an iPhone screen; the two rows read at a glance.
- Cons: a row of light tiles stands out on the dark page.

### Option B: dark studio tiles with logos drawn in white

- Pros: quieter page.
- Cons: logos with colour or a box (Marvel Studios) turn into white blocks.

### Option C: keep the cards, enlarge the icon

- Pros: smallest change.
- Cons: keeps the card inside a card and the unnamed platforms.

## Consequences

### Positive

- The platform rows name each service; the studio rows lose a frame.

### Negative

- The light tile is a grey chosen by eye (white at 93 %), not measured against every logo.

### Neutral

- The catalog page of a platform or studio is unchanged.

## References

- [ADR 0034](0034-apple-hig-pass.md)
