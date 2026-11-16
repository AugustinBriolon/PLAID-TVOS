# Plaid Server — play sources that have no direct link

Date: 2026-11-16 · Status: draft, not approved · Related: [multi-platform brief](2026-11-15-multi-platform-design.md),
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

1. The household adds the server's URL on the account portal, like any extension.
2. For `GET /stream/{type}/{id}.json`, the server asks the household's other extensions (configured on the
   server), keeps the sources that carry an `infoHash`, and returns them with a `url` pointing at itself:
   `https://<server>/play/{infoHash}/{fileIdx}?token=…`.
3. For `GET /play/…`, the server fetches the file with a torrent engine and serves it as a seekable HTTP
   stream (`Range` requests), fetching pieces in playback order.

The Apple TV app is unchanged: it ranks and plays these sources like any direct link.

Optional second job, same server: **audio remux for Samsung** (DTS/TrueHD → E-AC-3 with `ffmpeg`, video
untouched). Phase 0 measured that 5 titles in 20 have no sound on 2023+ Samsung TVs; this closes that gap and is
the "option B" of the phase 0 gate.

## 5. Constraints to solve

| Constraint | Options |
|---|---|
| HTTPS required by the portal and by tvOS | (1) a tunnel giving the server an HTTPS name (Tailscale Funnel, Cloudflare Tunnel) — no app change; (2) allow local-network HTTP in the app (`NSAllowsLocalNetworking` + local network permission) — an app change that goes through review |
| Access control | Every `/play` and `/stream` URL carries a per-household token; the server refuses anything else. Never an open relay |
| Disk | Pieces go to a size-capped cache on the server; nothing is stored on the Apple TV |
| Engine | An existing, maintained engine (libtorrent bindings or a Go/Node engine); none is written from scratch |
| Extension keys | The server stores the household's extension URLs (they embed keys) encrypted at rest, never in logs |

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
| 2. Hardening | Token auth, cache cap, encrypted config, ranker puts relay sources last | A request without token is refused; cache never exceeds its cap in a 3-film test |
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

## 9. Out of scope

Any peer-to-peer code in App Store targets; a relay hosted by Plaid; bundled content sources or indexers;
downloads kept for offline viewing.
