# Plaid for Titan OS TVs (Philips, JVC, Sharp) — test version

A hosted web app (ADR 0085), adapted from the Samsung app (`samsung/`, ADR 0059): browse the catalog, search, open a
film or a series, pair the TV with a Plaid account, pick a source from the account's extensions and play it.

Not in this version: profiles, « Ma liste », resume and progress sync, subtitles and audio track choice, purchases.
Titan OS lists MP4, MPEG-TS and WebM for direct files: MKV files and DTS-only audio will often not play.

## Test on a computer

Serve the folder next to a local Worker (the app calls the API on its own origin), then open it in a desktop
browser. Arrows move, Enter opens, Escape or Backspace goes back.

## Test on a Titan OS TV

Titan OS has no emulator. `scripts/package-titanos.sh` copies the app to `site/public/titan/`; once the owner has
published the site (`cd site && npx --prefix ../backend wrangler pages deploy public --project-name plaid-tv`), it is at
`https://plaidtv.com/titan/`:

1. Partner Portal (`partners.titanos.tv`): request DevView access, add the app's URL to the Sandbox.
2. On the TV, open DevView and pair it in the portal's Device Management with the code it shows.
3. Debug: enable the TV's debug mode, then `chrome://inspect` → « Discover network targets » (port 9222 or 7001 on
   Philips, 4725 on JVC).

## Publish

Partner Portal → « Add new app »: test URL, test account, assets (icon 1024×1024 without transparency, store icon
960×540, logo PNG 512 px high on transparency, 1–3 backgrounds 1920×1080 with the left half clear, 1–3 screenshots).
Titan runs an intake test (playback, keys) then full QA, 2–4 weeks; release needs business terms with Titan.
