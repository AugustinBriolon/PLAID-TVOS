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

## 4. Stream format mix (measured 2026-11-15)

`scripts/probe-stream-formats.sh` on the household's extension: top direct streams of 20 popular titles
(12 films, 8 series pilots), probed with `ffprobe`. The extension returned 1–2 direct files per title.
"Playable" means a supported container and video codec (H.264, HEVC, AV1, VP9, VC-1) plus at least one
audio track in AAC, AC-3, E-AC-3, Opus, MP3 or Vorbis.

| Metric | Value |
|---|---|
| Files probed | 39 |
| Playable on Samsung 2023+ | 26 (67 %) |
| Rank-1 file playable | 13 / 20 (65 %) |
| **Titles with at least one playable file** | **15 / 20 (75 %)** |
| Files blocked by DTS / TrueHD / FLAC-only audio | 13 |
| Files carrying PGS subtitles (unknown on Samsung) | 32 / 39 |
| Files also carrying text subtitles (SRT/ASS) | 22 / 39 (language not recorded) |
| Rank-1 files in Dolby Vision | 15 / 20 |

Titles with no playable file: The Shawshank Redemption, Interstellar, Oppenheimer, Chernobyl S1E1,
Peaky Blinders S1E1 — all DTS-only audio.

Reading:

1. **DTS is the main blocker.** Many "playable" files are playable only because they also carry an AC-3 or
   E-AC-3 track: a Samsung app must pick that track itself.
2. **Subtitles are the biggest unknown.** PGS is the dominant subtitle format; French text subtitles are not
   guaranteed. Must be checked on a real TV.
3. **Dolby Vision.** Samsung TVs do not decode Dolby Vision. Profile 7/8 files fall back to HDR10; profile 5
   files show wrong colours. The script does not record the profile yet.

## 5. Gate for phase 5 (Samsung) — not met

Go if **≥ 80 % of titles have at least one playable file**, and the Seller Office answers that web-bought
plans may be unlocked. Measured: **75 %**.

Options:

- **A. Samsung ranker profile:** prefer files with an AC-3/E-AC-3/AAC track and text subtitles. Cheap;
  leaves about 1 title in 4 without sound.
- **B. A + server-side audio transcoding** for the rest. Needs media processing hosting outside the Worker.
- **C. Android TV / Google TV instead:** libVLC runs there, so it plays what the Apple TV plays.

Next step before choosing: play a DTS+AC-3 file, a PGS-subtitled file and a Dolby Vision profile 5 file on a
real 2023+ Samsung TV through Samsung Remote Test Lab.

## Sources

- Samsung 2023 TV video specifications — developer.samsung.com/SmartTV/develop/specifications/media-specifications/2023-tv-video-specifications.html
- Samsung Checkout — developer.samsung.com/smarttv/develop/guides/samsung-checkout/samsung-checkout.html
- Samsung TV Seller Office certification Q&A — developer.samsung.com/tv-seller-office/faq/certification-process.html
- Apple App Review Guidelines 3.1.1, 3.1.1(a), 3.1.3(b), 4.7, 5.2.3 — developer.apple.com/app-store/review/guidelines/
- Stremio help center, Smart TV — stremio.zendesk.com/hc/en-us/articles/360021473791-Smart-TV
