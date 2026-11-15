# Phase 0 evidence — Samsung first

Date: 2026-11-15 · Brief: [2026-11-15-multi-platform-design.md](2026-11-15-multi-platform-design.md)

Question: can a Samsung TV play what the household's extensions return, can the app pass Samsung
certification, and can it unlock a plan bought on the web?

## 1. Usage today (production D1, active sessions)

| Kind | Device | Sessions |
|---|---|---|
| tv | Apple TV 4K (3rd gen) | 1 |
| tv | Apple TV HD | 1 |
| browser | Chrome on Mac, Safari on iPhone, curl | 1 each |

2 accounts in total. Usage data cannot rank platforms yet: the Samsung choice is the owner's bet, not a
measured demand.

## 2. What a Samsung TV decodes (Samsung 2023 TV video specification)

| Topic | Samsung 2023+ (Tizen 7+) | Apple TV with libVLC today |
|---|---|---|
| Containers | MKV, MP4, TS, WebM, AVI, MOV… — HEVC only in MKV/MP4/TS | All |
| Video | H.264 (UHD), HEVC Main/Main10 (8K), AV1, VP9 | All (4K HEVC slow on Apple TV HD) |
| Audio | AAC, AC-3, E-AC-3, Opus, MP3, Vorbis, LPCM | All |
| **DTS** | **Not supported since 2023 models (Tizen 7.0)** | Decoded |
| TrueHD, FLAC | Not listed | Decoded |
| Subtitles (PGS, embedded SRT) | Not documented for AVPlay | Rendered |

Consequence: a file whose only audio track is DTS or TrueHD has no sound on a recent Samsung TV, and the
app cannot fix it without server-side audio transcoding. The stream ranker would need a "Samsung" profile
that prefers files with an AC-3/E-AC-3/AAC track.

## 3. Store rules

| Question | Finding | Confidence |
|---|---|---|
| Does Samsung accept an app that plays streams from user extensions? | A comparable extension-based media app is in the Samsung TV store (2019/2021+ models). No written Samsung policy on add-ons found. | Precedent, not policy |
| Can the Samsung app unlock a plan bought on the web? | Samsung Checkout exists (2016+ models, privilege in manifest). Video services publicly document "subscribe on web, watch on Samsung" without in-app purchase. No written rule found either way. | Medium — ask Seller Office 1:1 Q&A before submitting |
| Apple TV: can a plan bought on the web unlock the app? | Yes, guideline 3.1.3(b) Multiplatform Services, **provided the same plans are also sold as in-app purchases** (they are). | High (guideline text) |
| Apple TV: can the app show a "subscribe on the web" button or link? | Only on the US storefront. Elsewhere (France): no button, link or call to action to an outside purchase, unless Apple grants a StoreKit External Purchase Link entitlement. | High (guideline 3.1.1(a)) |
| Admin plan override | Exists (`POST /api/admin/account/plan`, source `admin.grant`). Fixed on 2026-11-15: an Apple refund report no longer clears a plan granted by the admin or bought another way. | Tested |

## 4. Stream format mix — TO RUN

Run `scripts/probe-stream-formats.sh > stream-formats.tsv` on the Mac (it asks for one extension URL in a
hidden prompt), once per extension. It probes the top 3 direct streams of 20 popular titles with `ffprobe`
and prints, per file: container, video, HDR, audio tracks, subtitles, and whether a 2023+ Samsung TV plays
it (`samsung_2023_plays`) and shows its subtitles (`subtitles_on_samsung`).

Paste the counts here:

| Metric | Value |
|---|---|
| Files probed | |
| Playable on Samsung 2023+ | |
| Blocked by DTS/TrueHD-only audio | |
| PGS-only subtitles (unknown on Samsung) | |
| Titles with at least one playable rank-1..3 file | |

## 5. Gate for phase 5 (Samsung)

Go if **≥ 80 % of titles have at least one playable file among the top 3**, and the Seller Office answers
that web-bought plans may be unlocked. Below that, Samsung needs either a ranker profile plus audio
transcoding, or Android TV instead.

## Sources

- Samsung 2023 TV video specifications — developer.samsung.com/SmartTV/develop/specifications/media-specifications/2023-tv-video-specifications.html
- Samsung Checkout — developer.samsung.com/smarttv/develop/guides/samsung-checkout/samsung-checkout.html
- Samsung TV Seller Office certification Q&A — developer.samsung.com/tv-seller-office/faq/certification-process.html
- Apple App Review Guidelines 3.1.1, 3.1.1(a), 3.1.3(b), 4.7, 5.2.3 — developer.apple.com/app-store/review/guidelines/
- Stremio help center, Smart TV — stremio.zendesk.com/hc/en-us/articles/360021473791-Smart-TV
