# What Plaid can do, where it stops, and what the viewer sees

The entry point for limits. One row per real situation, not per feature. ADRs hold the reasons; this page holds the
current state. Update a row when its behaviour changes.

How to read a row:

- **Limit**: *ours* (plan, ceiling we chose), *third party* (provider behind an extension, TMDB, Apple, Cloudflare
  free plan), or *technical* (format, device).
- **Outcome**: works · works within a stated limit · fails with the real cause · fails with a misleading message ·
  fails silently · unknown.
- **Checked**: *replayed* = provoked on a simulator with the fault-injecting test extension; *test* = automated test;
  *code* = read in the code only; *device* = still needs real hardware.
- **Decision**: block cleanly · warn · accept and say so.

Audit of 2026-11-27. « Fixed » rows changed with ADR 0064, 0065 and 0066 and reach viewers with iPhone 1.3 /
Apple TV 1.4; the published versions still behave as in the « Before » column.

## 1. Household and account

| Situation | What happens | Limit | Before | Now | Checked | Decision |
|---|---|---|---|---|---|---|
| Two screens of one household play at once through the same provider account | The provider serves one address at a time and refuses the second | Third party (ADR 0062) | « Aucune source lisible sur cet appareil », or an endless loader | The provider's own message, or « refusé le lien (code 403) », plus the advice to give each profile its own extension | Replayed (simulated refusal) | Warn. The server cannot see playback, and sharing inside a household is allowed (ADR 0036) |
| One account used in two homes | Same refusal as above when the extension is shared | Third party | Same | Same | Replayed (simulated) | Warn |
| A provider that serves a placeholder video instead of an error | It plays as if it worked | Third party | Silent | Silent | Unknown: needs a real provider account | Accept; revisit with evidence |
| More Apple devices than the plan allows (Free 1, Pro 3) | The newest sign-in wins; the least recently used device is signed out | Ours (ADR 0036) | The device pushed out saw a bare sign-in screen (iPhone) or « retiré depuis un autre appareil » (Apple TV), up to 5 min late; the new device was told nothing | Both say why: the old one names the device limit at its next pulse, the new one names the screens it pushed out | Test (server), code (apps) | Warn |
| « Unlimited » devices on Ultra | 50 sessions per kind, then the oldest is signed out | Ours | Not stated anywhere | Not stated | Code | Say it or drop « unlimited » (open) |
| Plan goes back to Free with extra profiles and devices | Extra profiles stay on the devices; sync stops (402); extra sessions stay valid until the next sign-in | Ours | « Échec de l'envoi (402) » in Settings only | Unchanged | Code | Open: say « sync is Pro/Ultra » instead of an error |
| Same profile on two screens | Last writer wins per row, by each device's clock; an open Apple TV only pulls at launch | Ours (ADR 0053, 0063) | Silent | Unchanged | Code | Accept; documented |
| Profile deleted on another screen | Its local library is erased and the app switches to the first profile | Ours | Silent | Unchanged | Code | Open: one line saying so |
| Pairing an Apple TV with the 4-digit code | Works | Ours | A guessed code that had just been approved gave the guesser the account; a number used once could never be drawn again (500), and the 9,000 numbers would run out | New builds poll with a secret; guessing is rate-limited; dead codes free their number | Test | Block (ADR 0066) |
| Sign-in and sign-up abuse | No attempt limit on user login | Ours | Silent | Unchanged | Code | Open |

## 2. Playback

| Situation | What happens | Limit | Before | Now | Checked | Decision |
|---|---|---|---|---|---|---|
| An extension answers an error or times out | Its streams are missing | Third party | « Aucune source lisible sur cet appareil » | « <host> ne répond pas. Réessayez dans un moment. » | Replayed | Warn |
| No network when pressing Lecture | Nothing can be looked up | Technical | « Aucune source lisible sur cet appareil » | « Pas de connexion Internet » | Test | Warn |
| Extensions answer, nothing for this title | Nothing to play | Third party | « Aucune source lisible sur cet appareil » | « Vos extensions n'ont trouvé aucune source pour ce titre. » | Test | Warn |
| A link is refused when opened (403) | libVLC waits on it for good | Third party | Endless « Chargement de la vidéo… » | The link is asked after 8 s; a refusal moves to the next source, then says « refusé le lien (code 403) » | Replayed | Warn |
| A link never opens | Same | Third party | Endless loader | Dropped after 30 s for the next source | Test (rule), replayed (403 case) | Block the wait |
| The source cuts the file before the end | libVLC reports the end | Third party | Counted as a finished episode: marked seen, next episode started. Resuming past the cut: endless loader | Not a finished episode; the next source takes over at the same second, else « La source a interrompu la lecture » | Replayed | Block the false « seen » |
| The picture freezes mid-episode | Nothing arrives | Third party / network | Frozen picture, no indicator, for good | Loader after 3 s, next source after 30 s | Test (rule), replayed | Warn, then fall back |
| A link expires during a long pause | The link is dead | Third party | Generic « format ou lien expiré » | « Le lien de cette source a expiré. Relancez la lecture. » (404/410) | Test | Warn |
| 4K HEVC on an Apple TV HD | No hardware decoder: unwatchable | Technical (ADR 0007) | Tried last, then the generic message | Tried last, then « Ce fichier n'a pas pu être lu sur cet appareil » | Code | Open: exclude instead of trying |
| Torrent-only answers | Never playable | Technical | « Aucune source lisible sur cet appareil » | Same (this is the true cause here) | Test | Accept |
| A source picked by hand, or received from « Lire sur… », fails | No other source to fall back on | Ours | Generic message | Real cause | Code | Accept |
| Credits detection | Chapters when the file has them; otherwise the next episode only starts at the end | Technical (ADR 0064) | Card 60 s before the end cut the episode | Fixed | Replayed | Done |
| Playback failures in the admin | One number | Ours | No cause | Count per cause (`notice`, `link:403`, `ext_down`, `offline`, `cut`, `format`…) | Test | Done (ADR 0065) |

## 3. Catalog and screens without network

| Situation | What happens | Limit | Viewer sees | Checked | Decision |
|---|---|---|---|---|---|
| TMDB down or rate-limited | The home retries, then falls back to trending | Third party | « Catalogue indisponible » only when everything is empty; retries by itself | Test | Accept |
| « Catalogue indisponible » with answers but no titles | Cause still unknown | Unknown (ADR 0057) | Error, then automatic retry | `home_failed` codes | Open: read the `empty:` codes |
| Offline on the home | Skeletons for a long time, then an error | Technical | System error text | Code | Open: detect « no network » up front |
| Offline on a title page (iPhone) | The page shows with no error | Technical | Nothing | Code | Open |
| Offline on a hub, person or saga page | Looks like an empty catalog | Technical | « Aucun contenu » / « Impossible de charger » | Code | Open |
| Search fails (Apple TV) | « Réessayer » does nothing | Ours (bug) | Dead button | Code | Open: fix |
| Search fails (iPhone) | Blank screen | Ours (bug) | Nothing | Code | Open: fix |

## 4. Other features

| Situation | What happens | Limit | Viewer sees | Checked | Decision |
|---|---|---|---|---|---|
| « Lire sur… » to an Apple TV whose app is closed | The request waits 2 min | Ours (ADR 0060) | « Ouvrez Plaid sur … » | Replayed earlier | Accept |
| « Lire sur… » picked up, then the TV fails to play | The phone has already closed its player | Ours | Error on the TV only | Code | Open |
| Chromecast not found, or local network refused | Discovery never ends | Third party / permission | « Recherche… » for good | Device | Open: timeout and explanation |
| Chromecast playback | The phone converts: it must stay awake, in Plaid, on the same Wi-Fi | Technical (ADR 0060) | Not stated | Device | Say it |
| Download of a link that answers an error page | Saved and marked ready | Ours (bug) | A file that will not play | Code | Open: fix |
| Downloads | Only for allowlisted extensions (today: the demo one) | Ours (ADR 0037) | Button hidden otherwise | Code | Accept; the copy promises more (below) |
| Sync push with rows the server refuses (profile over the limit, bad id) | Dropped; the push answers success | Ours | Nothing | Code | Open: answer what was skipped |
| Crash on Apple TV | No crash reporter on tvOS | Third party (ADR 0055) | Nothing reaches us | Code | Accept |

## 5. Capacity

| Limit | Value | Source |
|---|---|---|
| Requests and written rows | 100,000 a day each (Cloudflare free plan) | ADR 0063 |
| What that covers | About 240 screen-hours a day, roughly 120 households in one evening | ADR 0063 |
| CPU per request | 10 ms | ADR 0051 |
| Next step | Workers Paid, 5 $ a month | ADR 0063 |
| App events | 3,000 an hour in total, then dropped silently | `backend/src/metrics.ts` |
| Tables never purged | `events`, `reports`, `cast_requests` (payloads can hold provider-keyed links), revoked `sessions`, `sync_tombstones` | Open |

## 6. Promises that say more than the product does

| Where | Says | Reality | Decision |
|---|---|---|---|
| App Store text | Progress and list follow you from screen to screen with a Plaid account | Sync is Pro and Ultra only | Fix the copy |
| Plans | « Appareils illimités » (Ultra) | 50 per kind | Fix the copy or state the ceiling |
| iPhone release notes | Offline downloads « pour les sources qui le permettent » | Only the demo extension is allowlisted | Fix the copy |
| Lifetime price | 99 € (ADR 0036), 149 € (portal), 149,99 € (release doc) | Three values | Pick one |
| Support page, privacy policy | Apple TV only; no crash data, events, reports, cast links | iPhone exists; all of these are collected | Update |

## 7. Next batches, by priority

Severity × how often it happens × how hard it is to notice.

1. **Copy that over-promises** (section 6): no code risk, removes support load and review risk.
2. **Offline and empty states**: detect « no network » once, and use it on every screen that today shows an empty
   catalog, a blank page or a dead button (section 3).
3. **Sync honesty**: a downgrade says « sync is Pro/Ultra »; a push answers what it skipped; a profile deleted
   elsewhere says so.
4. **Server hygiene**: attempt limit on user sign-in, purge of dead rows (cast payloads first), malformed bodies
   answer 400 instead of 500, session kind not taken from the client.
5. **Format exclusions**: stop offering what the device is known not to play (4K HEVC on Apple TV HD).
6. **Cast and downloads**: Chromecast timeout, « Lire sur… » failure reported back to the phone, download status check.

## How to replay a failure

The fault-injecting extension used for this audit lives outside the repository (test tool). It serves a silent video
and one extension address per failure mode: `ok`, `slow`, `err500`, `empty`, `notice` (a provider message with no
link), `link403`, `cut`, `stall`. Point the local household at one mode, launch the app with `-plaidDebugPlay`, and
compare the screen with the row above. Stop the simulators afterwards.
