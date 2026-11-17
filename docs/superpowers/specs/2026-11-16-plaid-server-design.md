# Plaid Server — play sources that have no direct link

Date: 2026-11-16, revised 2026-11-17 · Status: **abandoned by the owner on 2026-11-17**, kept for the record · Related: [multi-platform brief](2026-11-15-multi-platform-design.md),
[phase 0 evidence](2026-11-15-phase-0-evidence.md)

## 1. Goal

A household can play a source that an extension returns as an `infoHash` (peer-to-peer) instead of a direct
link, on every Plaid screen, **without any peer-to-peer code in an App Store binary**.

## 2. What the current system decides

Read from the code on 2026-11-16:

| Fact | Where | Consequence |
|---|---|---|
| The player opens only `http(s)` URLs; `infoHash` sources are listed with "Type de source non pris en charge sur Apple TV" | `Sources/Models/StreamItem.swift` (`playableURL`, `unplayableReason`) | The app needs a URL, nothing else |
| Extensions answer `GET {base}/stream/{type}/{id}.json` | `MediaService.fetchStreams` | A relay can be "one more extension" |
| Extension URLs must start with `https://` | `POST /api/account/addons` (`normalizeAddonUrl`) | A plain `http://192.168.x.x` home server is refused today |
| No App Transport Security exception in `project.yml` | — | tvOS refuses plain HTTP, including on the local network |
| The only App Review rejection is 4.3(a) (spam: too similar to existing apps) on version 2.0; Apple never reviewed a peer-to-peer feature of this app (confirmed by the owner, 2026-11-16) | ADR 0026 | The app is already under scrutiny as a look-alike: a peer-to-peer engine in the binary would add a 5.2.3 risk on top |

## 3. Options considered

| Option | App Store compliant | Decision |
|---|---|---|
| A. P2P engine inside the tvOS/iOS app | No (guideline 5.2.3; no BitTorrent client is accepted) | Rejected |
| A'. Engine hidden behind a remote flag | No (2.3.1 hidden features; developer account at risk) | Rejected, not negotiable |
| **B. Relay server run by the household** | Yes: the app only plays HTTP(S), as today | **Chosen** |
| C. Engine only in builds outside the App Store (macOS DMG, Android TV) | Yes | Later, as the packaging of B on macOS |
| D. Relay hosted by Plaid | Yes for Apple; Plaid then downloads and redistributes itself | Rejected (liability) |

## 4. Design

**Plaid Server** is a separate program the household runs on a machine it owns (Mac, NAS, mini PC). It is
distributed outside the App Store and is not mentioned in the App Store listing or in the tvOS app.

It behaves as a Plaid extension:

1. The household opens the server's converter page (`https://<server>/<token>/`), pastes the manifest URL of
   an extension, and gets a **wrapped** extension URL: `https://<server>/<token>/wrap/<base64url of the
   extension URL>/manifest.json`. The page computes it in the browser; the server stores nothing.
2. The household adds the wrapped URL on the account portal, like any extension.
3. For `GET …/wrap/<…>/stream/{type}/{id}.json`, the server asks the wrapped extension, turns each source that
   carries an `infoHash` into a `url` pointing at itself (`https://<server>/<token>/play/{infoHash}/{fileIdx}`),
   and passes sources that already have a `url` through unchanged.
4. For `GET …/play/…`, the server fetches the file with a torrent engine and serves it as a seekable HTTP
   stream (`Range` requests), fetching pieces in playback order.

The converter cannot live on `plaid-tv.pages.dev`: a Cloudflare Worker cannot run a torrent engine, and a relay
on Plaid's own infrastructure is option D (Plaid would download and redistribute itself).

The Apple TV app is unchanged: it ranks and plays these sources like any direct link.

Optional second job, same server: **audio remux for Samsung** (DTS/TrueHD → E-AC-3 with `ffmpeg`, video
untouched). Phase 0 measured that 5 titles in 20 have no sound on 2023+ Samsung TVs; this closes that gap and is
the "option B" of the phase 0 gate.

## 5. Constraints to solve

| Constraint | Options |
|---|---|
| HTTPS required by the portal and by tvOS | (1) a tunnel giving the server an HTTPS name (Tailscale Funnel, Cloudflare Tunnel) — no app change; (2) allow local-network HTTP in the app (`NSAllowsLocalNetworking` + local network permission) — an app change that goes through review |
| Access control | Every `/play` and `/stream` URL carries a per-household token; the server refuses anything else. Never an open relay |
| Disk | One film in the cache at a time, emptied at start (prototype); a size-capped cache when two screens must play at once. Nothing is stored on the Apple TV |
| Engine | An existing, maintained engine (libtorrent bindings or a Go/Node engine); none is written from scratch |
| Extension keys | The wrapped extension URL (it embeds keys) travels in the path of the wrapped URL: nothing at rest on the server, only the host name in logs. Only `https` extensions are called |

## 6. Risks, ranked

1. **App Review association.** If the listing, the site or the app present Plaid Server as "play torrents", review
   can reject the whole product. The server stays a separate product with its own page; review notes describe
   the app truthfully: it plays HTTP(S) links returned by user-configured extensions.
2. **Legal exposure of the household.** Unlike a direct link, peer-to-peer exposes the household's IP address
   and uploads what it downloads. In France this is what Arcom monitors. The server ships with upload disabled
   as far as the protocol allows, a clear first-run notice, and no bundled content source. Legal review is
   required before any public promotion (not done).
3. **Reliability.** Playback depends on swarm health; a source with few peers stalls. The ranker must keep
   direct links first and relay sources last.
4. **Support load.** A program on household hardware means installation and network questions.

## 7. Phases and gates

| Phase | Work | Gate |
|---|---|---|
| 0. Evidence | Count how many titles of the phase 0 sample have only `infoHash` sources; legal opinion on distributing the server | A table in `docs/`; a written go from the owner |
| 1. Prototype | Server on the owner's Mac: extension endpoint + one engine + Range streaming, behind a tunnel | A public-domain film (the demo extension's catalogue) plays and seeks on the Apple TV with the App Store build, untouched  **Passed 2026-11-16**: Big Buck Bunny played on an Apple TV HD through a Cloudflare quick tunnel (owner's check); prototype in `../PLAID-SERVER` |
| 2. Wrapper and hardening | Converter page, wrapped extensions, token auth, one-film cache, ranker puts relay sources last | A request without token is refused (**tested**); a wrapped extension's `infoHash` sources become play URLs (**tested with a stub extension, 2026-11-17**); a film found by hash alone plays on the Apple TV (**not verified**: the owner's network proxy blocks the demo torrent file and peer traffic) |
| 3. Samsung remux | `ffmpeg` audio remux endpoint | A DTS-only file plays with sound on a 2023+ Samsung TV (Remote Test Lab) |
| 4. Packaging | Embedded in the macOS DMG app (multi-platform phase 4) | Installing the DMG is enough; `spctl --assess` passes |

## 8. Decisions (2026-11-16, delegated by the owner)

- **HTTPS: a tunnel** (Tailscale Funnel or Cloudflare Tunnel). No change to the tvOS app, so nothing goes back
  through App Review. The local-network exception is not pursued.
- **Model: free and separate.** Plaid Server is not part of Pro or Ultra and is never sold: charging for a
  peer-to-peer relay would raise Plaid's liability and tie it to the App Store product. The repository stays
  private until the legal review; open-sourcing is decided after it.
- **Legal review is the gate between phase 2 and any distribution.** Phases 1 and 2 run only on the owner's own
  hardware, with public-domain or Creative Commons test files. No download link, no mention on the site, the
  portal or the App Store listing before a lawyer has answered in writing. Choosing the lawyer stays with the
  owner.

### Revision 2026-11-17 (owner's instruction)

- **The Creative Commons allowlist is lifted.** The server relays whatever the household's wrapped extension
  returns; the two demo films stay as a built-in extension. Automated tests and the assistant's checks keep
  using a stub extension and the Creative Commons films only.
- **The legal review no longer blocks the owner from sharing the server with testers.** It has not been done and
  is still recommended: risk 2 (the household's IP address is exposed and it uploads what it plays) is unchanged
  and now applies to every tester.
- **Nothing changes in the tvOS app or on TestFlight**: the feature is entirely in Plaid Server.

## 9. Evidence a third party can check

| Claim | Shown by |
|---|---|
| The relay is not open | `npm test` in `PLAID-SERVER`: every route answers `404` without the token |
| `infoHash` sources become playable links | `npm test`: wrapped stub extension, play URL carries hash and file index |
| Seeking works | `curl -H 'Range: bytes=…'` against `/play/…` returns `206` and exactly those bytes |
| It plays on the device | The App Store build of the tvOS app, untouched, plays a wrapped source on an Apple TV; `wrangler tail` is not involved, the server log shows no `play: failed` line |
| The app carries no peer-to-peer code | `grep -ri "infohash\|torrent" Sources/` finds only the "unsupported source" message |

## 10. Out of scope

Any peer-to-peer code in App Store targets; a relay hosted by Plaid; bundled content sources or indexers;
downloads kept for offline viewing.
