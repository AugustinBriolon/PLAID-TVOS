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

Audit of 2026-11-27. « Fixed » rows changed with ADR 0064 to 0067 and reach viewers with iPhone 1.3 /
Apple TV 1.4 (server rows: at the next Worker deploy); the published versions still behave as in the « Before » column.

## 1. Household and account

| Situation | What happens | Limit | Before | Now | Checked | Decision |
|---|---|---|---|---|---|---|
| Two screens of one household play at once through the same provider account | The provider serves one address at a time and refuses the second | Third party (ADR 0062) | « Aucune source lisible sur cet appareil », or an endless loader | The provider's own message, or « refusé le lien (code 403) », plus the advice to give each profile its own extension | Replayed (simulated refusal) | Warn. The server cannot see playback, and sharing inside a household is allowed (ADR 0036) |
| One account used in two homes | Same refusal as above when the extension is shared | Third party | Same | Same | Replayed (simulated) | Warn |
| A provider that serves a placeholder video instead of an error | It plays as if it worked | Third party | Silent | Silent | Unknown: needs a real provider account | Accept; revisit with evidence |
| More Apple devices than the plan allows (Free 1, Pro 3) | The newest sign-in wins; the least recently used device is signed out | Ours (ADR 0036) | The device pushed out saw a bare sign-in screen (iPhone) or « retiré depuis un autre appareil » (Apple TV), up to 5 min late; the new device was told nothing | Both say why: the old one names the device limit at its next pulse, the new one names the screens it pushed out | Test (server), code (apps) | Warn |
| « Unlimited » devices on Ultra | 50 sessions per kind, then the oldest is signed out | Ours | Not stated anywhere | Stated on the support page | Code | Done |
| Plan goes back to Free with extra profiles and devices | Extra profiles stay on the devices; sync stops (402); extra sessions stay valid until the next sign-in | Ours | « Échec de l'envoi (402) » in Settings only | The app stops sending; a 402 reads « La synchronisation fait partie des formules Pro et Ultra » | Test | Done. Extra sessions still stay until the next sign-in (accepted) |
| Same profile on two screens | Last writer wins per row, by each device's clock; an app reads the account at launch and when it comes back to the foreground (at most once a minute) | Ours (ADR 0053, 0063) | An Apple TV left suspended never saw the phone's list or progress until Plaid was force-quit | Read again on return to the foreground (Apple TV 1.6, iPhone 1.5) | Test | Done for suspended apps; an app open on screen still waits for its next foreground |
| Profile deleted on another screen | Its local library is erased and the app switches to the first profile | Ours | Silent | An alert names the profile, once | Test | Done |
| Pairing an Apple TV with the 4-digit code | Works | Ours | A guessed code that had just been approved gave the guesser the account; a number used once could never be drawn again (500), and the 9,000 numbers would run out | New builds poll with a secret; guessing is rate-limited; dead codes free their number | Test | Block (ADR 0066) |
| Approving an Apple TV from the iPhone app (Réglages › « Connecter une Apple TV ») | Works; 10 wrong codes lock the account and the address for 10 min | Ours (ADR 0098) | Only the web portal could approve; any signed-in account could approve codes at random, an expired code was « approved », the screen was never named | The app names the screen, then approves or refuses; wrong, expired and refused codes each say so | Test (server and rules); QR scan not seen (no camera on a simulator) | Done; scan to check on a real iPhone |
| Sign-in and sign-up abuse | Attempts counted per address and e-mail, in memory | Ours | No limit | 429 after 8 wrong passwords (15 min), 10 accounts an hour per address | Test | Slowed, not stopped (ADR 0067) |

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
| HEVC on an Apple TV HD | No hardware decoder: unwatchable | Technical (ADR 0007) | Tried last, then the generic message | Left out of « Lecture »; with nothing else, « Aucune source lisible sur cet appareil »; still listed in the source picker | Test | Done |
| Torrent-only answers | Never playable | Technical | « Aucune source lisible sur cet appareil » | Same (this is the true cause here) | Test | Accept |
| A source picked by hand, or received from « Lire sur… », fails | No other source to fall back on | Ours | Generic message | Real cause | Code | Accept |
| Resuming a series after its last played episode was finished | « Lecture » goes on with the first episode out and not seen yet | Ours (ADR 0099) | Started S1:É1 again | Names and plays the next episode | Test | Done |
| Next episode not out yet | The series leaves « Reprendre la lecture » | Ours (ADR 0099) | Same | Same; its page plays the new episode once it is out | Test (rule) | Accept |
| Credits detection | Chapters when the file has them; otherwise the next episode only starts at the end | Technical (ADR 0064) | Card 60 s before the end cut the episode | Fixed | Replayed | Done |
| Playback failures in the admin | One number | Ours | No cause | Count per cause (`notice`, `link:403`, `ext_down`, `offline`, `cut`, `format`…) | Test | Done (ADR 0065) |

## 3. Catalog and screens without network

| Situation | What happens | Limit | Viewer sees | Checked | Decision |
|---|---|---|---|---|---|
| TMDB down or rate-limited | The home retries, then falls back to trending, then upgrades itself to the full home once the catalogs answer (ADR 0091) | Third party | « Catalogue indisponible » only when everything is empty; retries by itself | Test | Accept |
| « Catalogue indisponible » with answers but no titles | Cause still unknown | Unknown (ADR 0057) | Error, then automatic retry | `home_failed` codes | Open: read the `empty:` codes |
| Offline on the home | Skeletons for a long time, then an error | Technical | « Pas de connexion Internet. Vérifiez le réseau, puis réessayez. » (was the system text) | Test (message) | Done for the message; the wait before it is unchanged |
| Offline on a title page (iPhone) | The page shows what the poster knew | Technical | The cause and « Réessayer » (was nothing) | Code | Done; not seen on screen |
| Offline on a hub, person or saga page | An empty first page counts as a failed load | Technical | A message and « Réessayer » on both apps (iPhone had no button) | Code | Done; not seen on screen |
| Search fails (Apple TV) | « Réessayer » searches again | Ours (bug fixed) | Working button (was dead) | Code | Done; not seen on screen |
| Search fails (iPhone) | The failure shows with « Réessayer » | Ours (bug fixed) | Message (was a blank page) | Code | Done; not seen on screen |

## 4. Other features

| Situation | What happens | Limit | Viewer sees | Checked | Decision |
|---|---|---|---|---|---|
| « Lire sur… » to an Apple TV whose app is closed | The request waits 2 min | Ours (ADR 0060) | « Ouvrez Plaid sur … » | Replayed earlier | Accept |
| « Lire sur… » picked up, then the TV fails to play | The phone has already closed its player | Ours | Error on the TV only | Code | Open |
| Chromecast not found, or local network refused | Discovery never ends | Third party / permission | After 8 s: what to check (same Wi-Fi, local network access) | Seen on the simulator | Done |
| Chromecast playback | The phone converts, on the same Wi-Fi; the sound is always stereo | Technical (ADR 0060) | Stated in the sheet and on the support page | Device | Done |
| Download of a link that answers an error page | Refused: failed download with its reason | Ours (bug fixed) | « La source a refusé le téléchargement (code …) » | Test (rule) | Done |
| Downloads | Only for allowlisted extensions (today: the demo one) | Ours (ADR 0037) | Button hidden otherwise | Code | Accept; the copy promises more (below) |
| Sync push with profiles over the plan's limit | Left out; the answer says how many | Ours | Settings: « N profil(s) restent sur cet appareil… » | Test | Done for profiles; rows with a bad id are still dropped silently |
| Crash on Apple TV | No crash reporter on tvOS | Third party (ADR 0055) | Nothing reaches us | Code | Accept |

## 5. Capacity

| Limit | Value | Source |
|---|---|---|
| Requests and written rows | 100,000 a day each (Cloudflare free plan) | ADR 0063 |
| What that covers | About 240 screen-hours a day, roughly 120 households in one evening | ADR 0063 |
| CPU per request | 10 ms | ADR 0051 |
| Next step | Workers Paid, 5 $ a month | ADR 0063 |
| App events | 3,000 an hour in total, then dropped silently | `backend/src/metrics.ts` |
| Tables never purged | `events`, `reports`, `sync_tombstones`. Cast requests, pairing codes and long-revoked sessions are now purged on write, and a delivered cast request drops its payload | ADR 0067 |

## 6. Promises that say more than the product does

| Where | Says | Reality | Decision |
|---|---|---|---|
| App Store text | Progress and list follow you from screen to screen with a Plaid account | Sync is Pro and Ultra only | Fixed in the draft (`docs/release/app-store-page.md`); the live listing changes with the next submission |
| Plans | « Appareils illimités » (Ultra) | 50 per kind | Ceiling stated on the support page |
| iPhone release notes | Offline downloads « pour les sources qui le permettent » | Only the demo extension is allowlisted | Support page says « extensions qui les autorisent »; past release notes left as they are |
| Lifetime price | 149,99 € on the web and the App Store | Web and App Store differed by 0,99 € (149 € and 149,99 €) | The owner chose 149,99 € everywhere (2026-12-09); the live Stripe price is replaced with `scripts/setup-stripe-live.sh` |
| Support page, privacy policy | Apple TV only; no crash data, events, reports, cast links | iPhone exists; all of these are collected | Updated 2026-11-27 |

## 7. What is still open

Everything ranked in the first audit was handled the same day (ADR 0065 to 0067) except:

1. **« Lire sur… » picked up, then the Apple TV fails to play.** Handled by ADR 0084 once the Worker, Apple TV 1.6 and
   iPhone 1.5 are out: the TV reports the outcome and the phone keeps playing with the reason. With an older Apple TV
   build the phone still closes 45 s after the pick-up without knowing.
2. **A client can declare itself a browser at sign-in** and escape the plan's device limit. Needs attestation
   (ADR 0058, postponed for its CPU cost).
3. **The attempt gates are per isolate.** A real rate limit needs Workers Paid or a Durable Object.
4. **The home's catalogs all fail while the weekly trends load** (`fb:url:-1`, then `fb:missing:f13`: a third of the
   installs, 2026-11-25 to 12-13). `-1` was the app's placeholder for a catalog that never answered, not a network
   error. Root cause still unknown (not reproduced on a simulator). Since ADR 0091 the reduced home upgrades itself
   to the full one (10 s later, then at each return to the foreground) and the code counts answered, missing and
   failing catalogs, the seconds since launch and the app state (`fb:o0m13e0t4b:missing`); `up:ok` / `up:…` say
   whether the upgrade worked. Read those codes from the next build before looking for the cause.
5. **A provider that serves a placeholder video instead of an error**: needs a real provider account to observe.
6. **Same profile on two screens**: last writer wins on each device's clock (accepted: system clocks are synced). An
   app now reads the account again when it comes back to the foreground; one left open on screen still does not
   see another screen's edits until then. Only 2 accounts used two screens in the week to 2026-12-08.
7. **Not seen on a screen yet**: the offline messages and retry buttons (the simulator shares the Mac's network),
   the « X a été déconnecté » alert, the iPhone sign-out explanation, and anything on real hardware (Chromecast,
   AirPlay, Apple TV HD).
8. **Lifetime price**: 149,99 € everywhere (owner, 2026-12-09). Earlier web buyers keep what they paid.

## How to replay a failure

The fault-injecting extension used for this audit lives outside the repository (test tool). It serves a silent video
and one extension address per failure mode: `ok`, `slow`, `err500`, `empty`, `notice` (a provider message with no
link), `link403`, `cut`, `stall`. Point the local household at one mode, launch the app with `-plaidDebugPlay`, and
compare the screen with the row above. Stop the simulators afterwards.
