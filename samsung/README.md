# Plaid for Samsung TV (Tizen) — test version

A first Samsung TV app (ADR 0059): browse the catalog, search, open a film or a series (seasons and episodes), pair
the TV with a Plaid account, pick a source from the account's extensions and play it with the remote.

Not in this version: profiles, « Ma liste », resume and progress sync, subtitles and audio track choice, the Top
Shelf, purchases. Files whose only audio is DTS / TrueHD have no sound on a 2023+ Samsung TV; they are listed last
with a warning (phase 0 evidence, `docs/superpowers/specs/2026-11-15-phase-0-evidence.md`).

## Two ways to test it

### 1. In the TV's browser (nothing to install) — recommended for a remote tester

Once the owner has done the two steps below, the tester opens the Samsung TV's web browser at
**https://plaid-tv.pages.dev/tv/**. Arrows move, OK opens, Back returns. Playback uses the browser's video player,
which reads MP4 / H.264 well and MKV less reliably than the installed app.

Owner, once:

```bash
cd backend && npx wrangler secret put TMDB_API_KEY
```

(paste the TMDB v3 key from `Config/Secrets.xcconfig`; the TV app reads TMDB through the Worker so the key is
never in a web page), then publish the site:

```bash
cd site && npx --prefix ../backend wrangler pages deploy public --project-name plaid-tv
```

### 2. As an installed app (`dist/Plaid-Samsung.wgt`) — Samsung's AVPlay player, more formats

`dist/Plaid-Samsung.wgt` is **unsigned**: a Samsung TV only installs a package signed with a Samsung certificate
that names that TV. It needs a computer on the same network as the TV:

1. Install Tizen Studio with the « TV Extensions » and « Samsung Certificate Extension » packages.
2. On the TV: Apps → type `1 2 3 4 5` on the remote → Developer mode ON, enter the computer's IP address → restart.
3. Tizen Studio → Device Manager: connect the TV (its IP), note its DUID.
4. Certificate Manager: create a Samsung certificate (sign in with a Samsung account), with that DUID.
5. Sign and install:

   ```bash
   tizen package -t wgt -s <certificate profile> -- samsung/dist/Plaid-Samsung.wgt
   sdb connect <TV IP>
   tizen install -n samsung/dist/Plaid-Samsung.wgt -t <device name>
   ```

## Rebuild

```bash
scripts/package-samsung.sh
```

Writes `samsung/dist/Plaid-Samsung.wgt` and the hosted copy in `site/public/tv/`.
