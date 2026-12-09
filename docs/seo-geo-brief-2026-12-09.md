# SEO / GEO brief: plaidtv.com, 2026-12-09

For: the developer who builds it. Owner: product. Market: France first (fr-FR), English later.
Builds on [aeo-audit-2026-12-08.md](aeo-audit-2026-12-08.md) (already shipped: product page at `/`, meta, Open Graph,
canonical, JSON-LD, sitemap, robots, llms.txt; Lighthouse 100/100/100/100) and [ADR 0081](adr/0081-product-page-on-apex-portal-on-app-subdomain.md).

## 0. Summary

**Goal as asked:** anyone who searches how to watch films and series with add-ons finds Plaid TV first, on Google and in
AI answers (ChatGPT, Perplexity, Google AI Mode / AI Overviews, Claude).

**Goal as it can be built:** be the #1 answer for **"add-ons / extensions on Apple TV, iPhone and iPad, from the App
Store"**, and own four adjacent clusters where Plaid has something nobody else has. Not the generic "add-on" query.

Why the scope is narrowed, in one paragraph: the generic add-on searches ("addons films séries", "meilleurs addons",
"addon films gratuits") are owned by a competitor's brand, Wikipedia, Reddit and guides that list piracy add-ons.
Ranking there needs naming that competitor (forbidden, see §1), sends people who want free pirated films (they churn and
complain), invites rights-holder reports and Google's piracy demotion, and App Review reads plaidtv.com (Guideline
2.3.1). The Apple TV slice, though, is open: **neither the best-known add-on player nor Kodi is on the Apple TV App
Store**; both need sideloading through Xcode on a Mac, re-signed every 7 days with a free account
([Kodi wiki](https://kodi.wiki/view/HOW-TO:Install_Kodi_on_Apple_TV_4_and_5_(HD_and_4K)),
[ElfHosted guide](https://docs.elfhosted.com/guides/media/stremio-on-apple-tv/)). The other add-on client found,
Project Exia, is also sideload-only on Apple TV ([its page](https://projectexia.com/guides/movie-tv-apps-iphone-ipad/)).
Plaid TV installs from the App Store in one click. That is the wedge.

**Top 5 actions, in order** (details in §5–§9):

1. `/extensions/` pillar page + 6 how-to guides answering "add-ons on Apple TV without a computer".
2. `/sagas/{slug}/` watch-order pages, statically generated from TMDB (largest volume Plaid can honestly own).
3. `/alternative-tv-time/` + `/comparatif/*` pages (Infuse, Plex, JustWatch, Apple TV app).
4. Bing Webmaster Tools + IndexNow + Wikidata item (ChatGPT and Copilot search through Bing; entity disambiguation).
5. One YouTube demo, App Store listing aligned word for word, press pitch to the sites that covered TV Time's closure.

No ranking can be promised. Realistic targets in §11.

## 1. Hard rules (read before writing anything)

| # | Rule | Why |
|---|---|---|
| R1 | **Never name the add-on competitor** (the one whose add-on protocol Plaid reads) anywhere: page text, title, meta, alt, URL, JSON-LD, llms.txt, file names, YouTube, posts. Also no "compatible with X add-ons". Say "extensions" and describe what they do. | Owner decision 2026-12-09. The brand is publicly tied to piracy add-ons; naming it draws App Review and rights-holder attention. |
| R2 | **No Kodi either**, unless the owner decides otherwise (§12, D2). Same reasoning. | Same risk profile. |
| R3 | **No piracy vocabulary**: "gratuit" next to films/séries/streaming, "streaming gratuit", "sans abonnement", torrent, P2P, debrid, "toutes les nouveautés", names of add-ons, names of release groups, screenshots showing a real add-on's source list. | Google demotes sites with valid DMCA notices; App Review 2.3.1 reads the marketing URL; attracts the wrong users. |
| R4 | **"Plaid TV hosts no video"** must appear on every page about extensions, with the sentence already on the home FAQ: extensions are optional and link sources the viewer has legal access to. Example extension in screenshots: the Creative Commons demo only. | Legal posture, App Review, and engines quote it. |
| R5 | **Every claim true in the shipped apps.** No feature that is in TestFlight only. Dates on every factual page. | App Review 2.3.1; a wrong fact repeated by an LLM is hard to undo. |
| R6 | **Entity name is "Plaid TV"**, never "Plaid" alone in a title, H1, `name` or first sentence. | Four-way name collision (fintech, an open-source media server with an Apple TV app, Pledd, Plaud): see audit §5. |
| R7 | **No App Store prices on the site** unless the page reads them from one source of truth kept in sync (ADR 0081 left them out; engines already quote store prices). | Web and store prices differ. |
| R8 | **Workers Free CPU budget (10 ms)**: every new public page is static (Pages, built at deploy), not rendered by the Worker per request. | `plaid-api` must fit the free plan (ADR 0051/0052). |
| R9 | **TMDB commercial agreement** must be signed (or its answer known) before shipping TMDB-backed public pages (§5.3). Credit TMDB on every such page. | `docs/release/tmdb-commercial-request.md`: paid app = commercial use. |

## 2. Market and SERP analysis

Research done 2026-12-09 from US-based search results and the 2026-12-08 French baseline (audit §5). Search volumes are
**not** measured here: no keyword tool was used. The developer or owner confirms volumes in Google Keyword Planner /
Search Console before ranking the backlog; the relative sizes below are an informed estimate.

### 2.1 Search intent clusters

| Cluster | Typical queries (fr / en) | Who ranks today | Volume (est.) | Plaid's chance | Play |
|---|---|---|---|---|---|
| **A. Generic add-on / piracy intent** | addons films séries, meilleurs addons 2026, addon films gratuits, best addons for movies | competitor's site, Wikipedia, Reddit, "best addons" listicles, IPTV sellers | very high | none without breaking R1–R3 | **Skip.** Win the people who then add "Apple TV" (cluster B). |
| **B. Add-ons on Apple TV / iPhone** | extensions apple tv, addons apple tv, app apple tv avec addons, installer addons apple tv sans ordinateur, lecteur addon iphone, media center apple tv app store, apple tv addons without sideloading | Kodi sideload guides (Technadu, Cloudwards, SafetyDetectives, MakeUseOf), sideload guides for the competitor, Reddit | medium–high | **high**: Plaid is the App Store answer | Pillar `/extensions/` + guides (§5.1). |
| **C. Best Apple TV media apps** | meilleures apps apple tv 2026, best media app apple tv, lecteur vidéo apple tv mkv, infuse ou plex | listicles (iGeeksBlog, BGR, Yahoo Tech, Documentarytube, a7la-home), Apple | high | medium (needs off-site roundups) | Comparison pages (§5.4) + get listed in roundups (§8). |
| **D. TV Time replacement** | alternative tv time, tv time fermé, remplacer tv time, appli suivi séries | Fnac L'Éclaireur, JustGeek, Korben, Clubic, iGen, Purebreak; apps BetaSeries, Simkl, Serializd, Bingers, Pledd | medium, decaying since July 2026 | medium–high now, falls each month | `/alternative-tv-time/` (§5.4). Ship first. |
| **E. Saga watch order** | ordre des films marvel, harry potter ordre, star wars ordre chronologique, fast and furious ordre | Allociné, Première, Numerama, Disney+, wikis | **very high** (evergreen, spikes on releases) | medium (strong incumbents, but Plaid has the data and both orders) | Programmatic `/sagas/` (§5.3). |
| **F. Release calendar / "when is next episode"** | sortie saison 3 X, prochain épisode X, calendrier séries décembre | Allociné, Numerama, Netflix, news | very high, news-driven | low (needs news speed) | Later; only a `/calendrier/` hub page now. |
| **G. Household / Apple TV how-to** | profil enfant apple tv code, sous-titres français auto apple tv, lire mkv dts apple tv, top shelf apple tv | Apple Support, forums | low–medium, low competition | **high** | Guides (§5.2). |
| **H. Brand** | plaid tv, plaid apple tv, plaid films séries | fintech, open-source PLAID, Pledd, Plaud | low but critical | high if R6 + §7 done | Entity work (§7). |

### 2.2 Competitive landscape (what each owns)

| Player | Platforms | Add-ons | On Apple TV App Store | Owns in search |
|---|---|---|---|---|
| Add-on competitor (unnamed, R1) | desktop, Android, web; iOS/tvOS by sideload or web | yes | **no** | cluster A |
| Kodi | everywhere; Apple TV by Xcode sideload | yes | **no** | Kodi install guides |
| Infuse | Apple only | no (plays files, Plex/Jellyfin/Emby servers) | yes | C, "lecteur MKV apple tv" |
| Plex / Jellyfin / Swiftfin | all | no (own server) | yes | C |
| JustWatch | web, apps | no | yes | "où regarder", F |
| Apple TV app | Apple | no | built in | C, brand |
| BetaSeries / Simkl / Serializd / Bingers / Pledd | phone, web | no | mostly no tvOS player | D |
| **Plaid TV** | Apple TV, iPhone, iPad (+ Titan OS at /titan) | **yes, from the App Store** | **yes** | nothing yet |

Plaid's unique combination, to repeat on every page: **native Apple TV app from the App Store + extensions + where-to-
watch + saga order + release calendar + household profiles with PIN**. No other row has more than two of these.

### 2.3 How AI answers pick sources (what matters for GEO)

- Google AI Overviews / AI Mode split a question into sub-queries ("query fan-out") and cite pages that rank for several
  of them; pages ranking for the main query and one fan-out were ~51 % of citations, ~68 % of cited pages were outside
  the top 10 ([Search Engine Land](https://searchengineland.com/ai-overview-fan-out-rankings-boost-citation-odds-466426),
  [Ahrefs](https://ahrefs.com/blog/how-to-rank-in-ai-overviews), vendor studies). → **Many narrow pages that each answer
  one sub-question beat one long page.**
- ChatGPT search and Copilot use **Bing**'s index; Perplexity cites Reddit heavily; YouTube is a top cited domain in
  AI Overviews (audit §2, vendor data). → Bing indexing, one Reddit presence, one YouTube video.
- Engines quote facts, numbers, dates and tables, and repeat the App Store listing today (audit §5). → Facts, not
  adjectives; keep the store listing and the site in the same words.

## 3. Positioning and messaging

**Entity line (verbatim everywhere, R6):**
> Plaid TV, l'app films et séries avec extensions pour Apple TV, iPhone et iPad.

The current entity line has no "extensions"; adding it is the single change that ties the brand to cluster B.
Owner to confirm (§12, D1); App Store subtitle may not repeat it word for word (Guideline 2.3.7 limits), keep meaning.

**Lead for extension pages (answer-first, 40–60 words):**
> Plaid TV est une app pour Apple TV, iPhone et iPad, disponible sur l'App Store, qui lit les films et séries de vos
> extensions. Ajoutez l'adresse d'une extension sur votre compte : elle apparaît sur tous vos écrans, sans ordinateur,
> sans Xcode et sans réinstaller l'app tous les 7 jours. Plaid TV n'héberge aucune vidéo.

Vocabulary: always "extension" in French UI and copy (matches the app). Use "add-on" / "addon" only once per page, in a
definition sentence ("Une extension, parfois appelée add-on, est…"), so the page matches both spellings without
stuffing.

## 4. Keyword map

Priority: P1 = ship in phase 1, P2 = phase 2, P3 = phase 3. One primary query per URL; secondaries go in H2s and FAQ.

| URL | Primary (fr) | Secondaries | Cluster | P |
|---|---|---|---|---|
| `/` | app films et séries apple tv | plaid tv, quoi regarder ce soir apple tv, app apple tv iphone ipad | H, C | done, update |
| `/extensions/` | app apple tv avec extensions | addons apple tv, extensions apple tv app store, media center apple tv, lecteur extensions iphone | B | P1 |
| `/extensions/ajouter/` | ajouter une extension apple tv | installer addon apple tv, adresse manifest extension | B, G | P1 |
| `/extensions/sans-ordinateur/` | addons apple tv sans ordinateur | sans sideload, sans xcode, sans jailbreak, app store | B | P1 |
| `/extensions/creer/` | créer une extension | protocole extension, manifest.json, flux direct | B (developers) | P2 |
| `/alternative-tv-time/` | alternative tv time | tv time fermé, remplacer tv time, appli suivi séries apple tv | D | P1 |
| `/comparatif/infuse/` | plaid tv ou infuse | infuse alternative, lecteur apple tv | C | P2 |
| `/comparatif/plex/` | plaid tv ou plex | plex sans serveur | C | P2 |
| `/comparatif/justwatch/` | plaid tv ou justwatch | où regarder apple tv | C | P2 |
| `/comparatif/app-tv-apple/` | alternative app tv apple | suivre ses séries apple tv | C | P2 |
| `/meilleures-apps-apple-tv/` | meilleures apps apple tv 2026 | apps films séries apple tv | C | P2 |
| `/sagas/` | ordre des sagas films | films dans l'ordre chronologique | E | P2 |
| `/sagas/{slug}/` | ordre des films {saga} | {saga} ordre chronologique, ordre de sortie, combien de films | E | P2 |
| `/guides/profil-enfant-apple-tv/` | profil enfant apple tv avec code | contrôle parental films apple tv | G | P2 |
| `/guides/sous-titres-francais-apple-tv/` | sous-titres français automatiques apple tv | taille sous-titres apple tv | G | P2 |
| `/guides/lire-mkv-apple-tv/` | lire mkv sur apple tv | dts truehd apple tv, pgs sous-titres | G, C | P2 |
| `/guides/importer-letterboxd/` | importer historique letterboxd | | G | P3 |
| `/guides/top-shelf-apple-tv/` | top shelf apple tv | reprendre la lecture accueil apple tv | G | P3 |
| `/calendrier/` | calendrier des sorties séries | prochains épisodes | F | P3 |
| `/nouveautes/` | plaid tv nouveautés | changelog | H | P1 (move from home) |
| `/presse/` | plaid tv presse | logo, captures, fiche | H | P1 |
| `/a-propos/` | qui fait plaid tv | | H (E-E-A-T) | P1 |
| `/en/…` | apple tv addons app store, best addon player apple tv | | B in English | P3 (§12, D3) |

Words never targeted (R1–R3): the competitor's name and "vs"/"alternative" with it, Kodi (unless D2), torrent, debrid,
"films gratuits", "streaming gratuit", names of add-ons, IPTV.

## 5. Content specs

Each page follows the template in §6. Lengths are guides, not targets: stop when the question is answered.

### 5.1 `/extensions/` (pillar, P1)

Sections (H2s phrased as the questions people type):
1. Answer-first lead (§3).
2. « Qu'est-ce qu'une extension ? » Definition with "add-on" once; what an extension returns (a list of sources for a
   title); what Plaid TV does with it (asks every enabled extension in parallel, ranks by what the device decodes and the
   TV displays, plays the best in one click; manual picker with resolution, HDR, audio, languages, size).
3. « Pourquoi c'est rare sur Apple TV » : most extension players are not on the Apple TV App Store and need a Mac, Xcode
   and a re-install every 7 days with a free Apple account. No competitor named (R1, R2): "la plupart des lecteurs
   d'extensions" is enough.
4. « Ajouter une extension en 3 étapes » (summary, links to `/extensions/ajouter/`).
5. Facts table: platforms, App Store availability, profiles (up to 6), per-profile on/off, formats (MKV, DTS/TrueHD,
   SRT/PGS via libVLC), French audio/subtitle auto-pick, subtitles from extensions, next episode from the same source
   group, what is **not** supported (no P2P: sources without a direct link are listed, not playable; no transcoding;
   4K HEVC slow on Apple TV HD; offline downloads only for allowlisted extensions). Limits build trust and answer
   fan-out sub-queries.
6. Legal block (R4).
7. FAQ (5–8 Q, see §6).
8. CTA: App Store badge + "Ouvrir mon compte" (app.plaidtv.com).

Source of facts: `README.md` §Scope and §Configure extensions. Screens: Creative Commons demo extension only (R4).

### 5.2 Guides (P1–P3)

`/extensions/ajouter/`: numbered steps with one screenshot each: pair Apple TV (QR code), open app.plaidtv.com, paste the
extension address, portal checks it (sample title, warns if no direct link), turn it on per profile in Réglages →
Extensions. Troubleshooting: "aucune source", "source non lisible" (no direct link), plan cap reached.
`/extensions/sans-ordinateur/`: the same promise answered as a comparison of methods: App Store app (Plaid TV) vs
sideloading (Mac + Xcode, 7-day re-sign, generic, no product named) vs server-based setups (needs a home server). Table.
`/extensions/creer/` (P2): what Plaid reads from a manifest and a stream response (fields used: stream resource, types,
id prefixes, `bingeGroup`, `proxyHeaders`, subtitles resource with `videoSize` / `filename`), and that direct links are
required. Write it as Plaid's own spec; do not name the protocol's origin (R1). Attracts extension authors, who link.
Other guides: one question per page, 300–700 words, steps, a screenshot, a short FAQ.

### 5.3 `/sagas/` programmatic pages (P2, gated by R9)

- One page per collection with ≥ 3 films and a real audience (start with the top 50–100 TMDB collections by popularity,
  French titles). Hub `/sagas/` lists them.
- Each page: H1 « {Saga} : dans quel ordre regarder les films ? »; answer-first lead naming the count and the first
  film; **two ordered lists** (release order, story order) as `<ol>`; per film: French title, year, runtime, one line;
  total runtime; "dernière mise à jour" date; what's next (announced films with date); a "Regarder dans Plaid TV" CTA
  (the app shows both orders). `ItemList` JSON-LD.
- **Uniqueness is mandatory** (Google's scaled-content-abuse policy): story order must be curated per saga (it is not in
  TMDB), plus 2–4 sentences written by a person per saga on why that order. Pages without curated content stay
  `noindex` until written. Start with 20 hand-checked sagas, not 100 thin ones.
- Build: a script reads TMDB at build time, writes static HTML into `site/public/sagas/` (R8), refreshes weekly via the
  existing deploy; story-order data lives in a reviewed JSON file in the repo (reuse what `SagaOrder` /
  `SagaTimelineViewModel` already encode, do not duplicate the logic: export it).
- Images: TMDB posters only under the TMDB agreement (R9), lazy, `width`/`height` set, credit line.

### 5.4 Comparison and TV Time pages (P1–P2)

- `/alternative-tv-time/`: what happened (closed 15 July 2026, export no longer available), what Plaid TV keeps (series
  tracking, upcoming episodes, release calendar with reminders, household profiles) and adds (Apple TV app, where to
  watch, extensions), honest limits (no TV Time history import if that is true: check; Letterboxd import exists),
  table vs BetaSeries, Simkl, Serializd, Bingers on facts only. Every cell checked on the date shown. Naming TV Time and
  these trackers is allowed (closed or non-add-on services, owner OK for TV Time in ADR 0081; confirm the others, D4).
- `/comparatif/*`: same template: "en bref" verdict in 2 lines ("Choisissez Infuse si…, Plaid TV si…"), fact table,
  who each is for, FAQ. Fair verdicts get cited; one-sided ones do not.
- `/meilleures-apps-apple-tv/`: a genuine roundup (8–12 apps, Plaid TV included and labelled as ours), updated
  quarterly. Listicles are the page type AI answers cite most (vendor data, audit §2).

## 6. Page template and on-page rules

- `<title>`: `{Primary query, natural wording} | Plaid TV` ≤ 60 chars. Meta description ≤ 155 chars, contains the answer.
- One H1 = the question or the promise. H2s = sub-questions (fan-out). No H-level skipping.
- **Answer-first**: the first 40–60 words answer the page's question completely, with "Plaid TV" in them.
- Facts block (table or `<dl>`) high on the page. Numbers and dates over adjectives.
- "Mis à jour le {date}" visible + `dateModified` in JSON-LD, changed only when content changes.
- FAQ: 4–8 real questions (from Search Console queries once available, from the AEO prompt set until then), each
  answer self-contained in 1–3 sentences.
- Internal links: every page links to its pillar and 2–3 siblings with descriptive anchors; pillar links to all
  children; home links to the 4 pillars (`/extensions/`, `/sagas/`, `/alternative-tv-time/`, `/meilleures-apps-apple-tv/`).
  Breadcrumbs on every page below home.
- CTA: official App Store badge with campaign link `https://apps.apple.com/app/id6834354595?pt={provider}&ct={page-slug}`
  so App Store Connect shows which page converts. Plus Smart App Banner:
  `<meta name="apple-itunes-app" content="app-id=6834354595">`.
- Images: WebP/AVIF, explicit size, descriptive French `alt` (no keyword lists), one OG image per page (1200×630) with
  the page's H1 on it.
- Footer on every page: entity line, "Plaid TV n'héberge aucune vidéo", TMDB credit, "Sans lien avec Plaid Inc.",
  links to À propos, Presse, Support, Confidentialité.
- Author: pages are signed by a real person ("Augustin, développeur de Plaid TV") with a short bio on `/a-propos/`
  (first-hand experience is what Google's guidance and engines reward). Owner to confirm (D5).

## 7. Technical SEO and GEO checklist

Already done (keep): server HTML, canonical, OG, JSON-LD `SoftwareApplication`, robots with `Sitemap:`, llms.txt,
`noindex` on portal/admin, Lighthouse 100.

To do:

| # | Item | Detail | P |
|---|---|---|---|
| T1 | Static generation for new pages | All new public pages are files under `site/public/` built by a script; shared header/footer/template from `backend/src/pages/ui-kit.ts` (export, don't copy). Add the paths to `_routes.json` `exclude` so the Worker never runs (R8). | P1 |
| T2 | URL conventions | lowercase, French words, hyphens, trailing slash, no accents in slugs, `www` → apex 301, `/x` → `/x/` 301. One canonical per page, self-referencing. | P1 |
| T3 | Sitemap | Generated at build from the page list, real `lastmod`; split into `sitemap-pages.xml` and `sitemap-sagas.xml` under a sitemap index. | P1 |
| T4 | Bing Webmaster Tools + IndexNow | Verify plaidtv.com in Bing WMT (import from Search Console), submit the sitemap, add an IndexNow key file and ping on deploy for changed URLs. ChatGPT search and Copilot read Bing. | P1 |
| T5 | Structured data | `Organization` (name Plaid TV, url, logo, `sameAs`: App Store, YouTube, Wikidata, social), `WebSite`, `SoftwareApplication` per platform (`operatingSystem` tvOS / iOS / iPadOS, `applicationCategory` EntertainmentApplication, `offers` price 0 EUR), `BreadcrumbList`, `Article` (+ `author`, `datePublished`, `dateModified`) on guides, `ItemList` on sagas, `FAQPage` (no rich result for most sites since 2023, still parsed; harmless). **No `aggregateRating`** unless copied from a real, cited source and kept current. Validate with Rich Results Test. | P1 |
| T6 | Entity disambiguation | `Organization.disambiguatingDescription` = "Application films et séries avec extensions pour Apple TV, iPhone et iPad. Sans lien avec Plaid Inc." Same sentence in llms.txt and `/a-propos/`. Create a **Wikidata** item (instance of: software application; official website; App Store ID P3861; developer; country France) and link it in `sameAs`. | P1 |
| T7 | Crawlers | Keep `User-agent: *` open. Explicitly do not block OAI-SearchBot, PerplexityBot, Claude-SearchBot, Googlebot, Bingbot. GPTBot / Google-Extended (training) stay allowed unless the owner objects (D6). | done, check |
| T8 | llms.txt | Regenerate at build: add `/extensions/`, guides, comparisons, sagas hub, with one line each; mention extensions in the summary (respecting R1). Optional `llms-full.txt` with the pillar pages' text. | P1 |
| T9 | Performance budget | Per page: LCP < 1.5 s mobile, CLS < 0.05, INP < 100 ms, HTML+CSS < 60 kB, JS 0 kB by default (the home's reveal script is the exception). Fonts preloaded, subset. CI check with Lighthouse CI on 5 representative URLs; fail under 95. | P1 |
| T10 | Accessibility | Landmarks, alt, contrast, focus visible, `lang="fr"`; it is also parsed by engines. | P1 |
| T11 | Hreflang (when `/en/` ships) | `fr-FR`, `en`, `x-default` → fr, reciprocal on every pair. | P3 |
| T12 | 404 / redirects | A useful 404 (search box + pillars), 301 map for any renamed URL, no soft 404s on empty saga pages. | P1 |
| T13 | Analytics | Cloudflare Web Analytics (no cookie, no banner) on public pages; Search Console + Bing WMT; App Store Connect campaign report (§6). No third-party trackers (App Privacy answers stay true). | P1 |
| T14 | Cache | Static pages `Cache-Control: public, max-age=300, stale-while-revalidate=86400` via `_headers`; images immutable with hashed names. | P1 |

## 8. Off-site (GEO depends on this more than on the site)

| # | Action | Owner | Detail |
|---|---|---|---|
| O1 | App Store listing aligned | owner | Same entity line, "extensions" in description; keywords field: `extensions,addons,lecteur,media,mkv,sagas,calendrier,séries,profils` style (no competitor names, Guideline 2.3.7). Promo text = entity line. Engines quote the store first today. |
| O2 | YouTube | owner | 60–90 s demo « Des extensions sur Apple TV, depuis l'App Store, sans ordinateur » (CC demo extension), French title/description starting with the entity line, chapters, link to `/extensions/`. Then one short per guide. |
| O3 | Press | owner | Pitch the sites that covered TV Time's closure and its alternatives (iGen, JustGeek, Korben, Clubic, Journal du Geek, Fnac L'Éclaireur, Purebreak) and Apple TV roundups (iPhoneSoft, MacG, Frandroid). Angle: "seule app à extensions sur l'App Store Apple TV" only if verified true on the pitch date. `/presse/` has logo, screens, facts, contact. |
| O4 | Reddit / forums | owner | r/appletv, r/tvos, French subs and MacG/iGen forums: answer real questions, disclose being the developer, one link max. No sock puppets (Google spam policy + Reddit bans). |
| O5 | Directories | owner | AlternativeTo (listed against Infuse, Plex, TV Time, JustWatch only, R1), Product Hunt launch, Apple TV app directories. |
| O6 | Extension authors | owner | Once `/extensions/creer/` exists, contact authors of legal extensions (public-domain, Creative Commons, personal-server bridges) to mention Plaid TV as a supported client. Natural, relevant links. |
| O7 | Brand consistency | owner | Same name, logo, entity line on X/Bluesky/Instagram/LinkedIn bios, all linked in `Organization.sameAs`. |

## 9. Roadmap

| Phase | Weeks | Ships | Done when |
|---|---|---|---|
| 1 Foundations | 1–3 | T1–T10, T12–T14; `/extensions/`, `/extensions/ajouter/`, `/extensions/sans-ordinateur/`, `/alternative-tv-time/`, `/nouveautes/`, `/presse/`, `/a-propos/`; entity line on home; Bing + IndexNow; Wikidata; O1, O2 | all URLs indexed in Google and Bing; Rich Results Test clean; Lighthouse ≥ 95 |
| 2 Authority | 4–8 | 20 curated `/sagas/` + hub (if R9 cleared), 4 `/comparatif/`, `/meilleures-apps-apple-tv/`, 3 guides, `/extensions/creer/`; O3–O6 | 5+ referring domains; first saga pages in top 20 |
| 3 Scale | 9–16 | sagas to 50–100 (only curated), remaining guides, `/calendrier/` hub, `/en/` if D3 = yes | see §11 |

Phase 3 as built (2026-12-09, [ADR 0089](adr/0089-every-curated-saga-on-the-site.md)): the 23 sagas the apps curate, not 50–100; a calendar guide instead of a `/calendrier/` data page; no `/en/` while the apps are French only (D3 = no for now).

Each phase: commit and deploy per page, re-run the AEO prompt set (scheduled task `plaid-aeo-remeasure`, 2027-01-08).

## 10. Acceptance criteria per page (definition of done for the developer)

- [ ] Static file under `site/public/`, excluded from the Worker in `_routes.json`.
- [ ] Title ≤ 60, description ≤ 155, one H1, answer-first lead with "Plaid TV" in the first sentence.
- [ ] Canonical, OG (own image), JSON-LD valid in Rich Results Test, breadcrumb.
- [ ] "Mis à jour le" date and matching `dateModified`.
- [ ] R1–R4 grep clean: no competitor name, no Kodi (unless D2), no piracy words. Add a build check that fails on a
      deny-list (`scripts/` + list in repo), so a later edit cannot slip one in.
- [ ] Every feature claim checked against the shipped app version (R5); facts table cites the app version.
- [ ] In sitemap with `lastmod`, pinged through IndexNow, listed in llms.txt.
- [ ] 2+ internal links in, 2+ out; App Store link carries `ct={slug}`.
- [ ] Lighthouse mobile ≥ 95 on all four scores; no JS unless justified.
- [ ] Seen on screen (desktop and 375 px) before deploy.

## 11. KPIs and measurement

| KPI | Source | Baseline 2026-12-08 | 90-day target | 6-month target |
|---|---|---|---|---|
| Indexed pages | Search Console, Bing WMT | 3 | 30 | 80+ |
| Top 3 for "app apple tv extensions" / "addons apple tv" (fr) | Search Console position | not ranking | top 10 | top 3 |
| Top 3 for "alternative tv time" | Search Console | not ranking | top 10 | top 5 (cluster decays) |
| Saga pages in top 10 | Search Console | 0 | 3 | 15 |
| Brand query "plaid tv" shows plaidtv.com #1 | manual, signed out | no | yes | yes |
| AEO prompt set: cited / 20, per engine | manual, monthly (audit §1) | Google 0, ChatGPT 3 | Google 4, ChatGPT 8 | 10+ each, 0 wrong-entity answers |
| Referring domains | Bing WMT / Search Console links | ~0 | 10 | 30 |
| App Store page views from web (`ct` campaigns) | App Store Connect | n/a | measured | growing month on month |

Add 5 prompts on extensions to the AEO set: « app apple tv avec extensions », « addons apple tv sans ordinateur »,
« lecteur d'extensions iphone app store », « comment ajouter une extension sur apple tv », « apple tv addons app store ».

## 12. Decisions the owner must take before phase 1

| # | Decision | Recommendation |
|---|---|---|
| D1 | Put "extensions" in the entity line and App Store description | Yes: it is the only claim that ties Plaid TV to the query asked for. App Review already knows the feature. |
| D2 | Name Kodi (e.g. a guide "Kodi sur Apple TV : pourquoi c'est compliqué") | No. The volume is real but the same reasoning as R1 applies, and the page would mostly send traffic looking for piracy builds. |
| D3 | English site `/en/` | Later (phase 3): the English add-on SERP is larger but Reddit-dominated; French first wins faster. |
| D4 | Name BetaSeries, Simkl, Serializd, Bingers, Infuse, Plex, JustWatch on comparison pages | Yes, facts only, dated, fair verdict. None is tied to piracy. |
| D5 | Sign pages with the owner's first name and a short bio | Yes (E-E-A-T, first-hand). First name only if privacy matters. |
| D6 | Allow AI training crawlers (GPTBot, Google-Extended) | Keep allowed: being in training data helps unprompted mentions; no downside for a marketing site. |
| D7 | TMDB agreement before saga pages | Send the drafted request now; saga pages wait for the answer (R9). |

Decided 2026-12-09: D1 yes, D4 yes, D5 yes without the owner's name, and "add-on" allowed once, in the definition on
`/extensions/` ([ADR 0087](adr/0087-static-marketing-pages-on-pages.md)). D2, D3, D6 and D7 stay open.

## 13. What not to do

- No pages for the generic add-on/piracy queries, no "best addons" list, no add-on names, no "free films".
- No AI-generated pages at scale, no doorway pages per city/device, no near-duplicate saga pages.
- No paid links, link exchanges, PBNs, fake reviews, Reddit sock puppets.
- No cloaking or hidden text for bots; llms.txt says what the pages say.
- No popups or interstitials on mobile; no cookie banner (none needed with Cloudflare Web Analytics).
- No promise of the #1 spot to anyone: track §11 and adjust each month.

## Sources

- Search results read 2026-12-09: [iGeeksBlog](https://www.igeeksblog.com/best-apple-tv-apps/),
  [BGR](https://www.bgr.com/2127299/essential-apple-tv-apps-you-should-use/),
  [Wikipedia, add-on competitor](https://en.wikipedia.org/wiki/Stremio),
  [Project Exia](https://projectexia.com/guides/movie-tv-apps-iphone-ipad/),
  [Kodi wiki](https://kodi.wiki/view/HOW-TO:Install_Kodi_on_Apple_TV_4_and_5_(HD_and_4K)),
  [ElfHosted](https://docs.elfhosted.com/guides/media/stremio-on-apple-tv/),
  [Technadu](https://www.technadu.com/?p=8711), [Cloudwards](https://www.cloudwards.net/kodi-sideloading-guide),
  [JustGeek](https://www.justgeek.fr/?p=152846), [Korben](https://korben.info/remplacer-tv-time-alternatives-suivi-series.html),
  [Clubic](https://clubic.com//actualite-624286-tv-time-a-ferme-mais-cette-nouvelle-appli-peut-recuperer-votre-historique.html),
  [iGen](https://www.igen.fr/app-store/2026/07/clap-de-fin-pour-tv-time-lapp-de-suivi-de-series-et-de-films-156897),
  [Fnac L'Éclaireur](https://leclaireur.fnac.com/article/682059-tv-time-disparait-quelle-alternative-pour-suivre-ses-series-en-cours/),
  [a7la-home](https://fr.a7la-home.com/best-apps-apple-tv/).
- AI search: [Search Engine Land, fan-out study](https://searchengineland.com/ai-overview-fan-out-rankings-boost-citation-odds-466426),
  [Ahrefs](https://ahrefs.com/blog/how-to-rank-in-ai-overviews),
  [Google, AI features guide](https://developers.google.com/search/docs/fundamentals/ai-optimization-guide), and the
  sources listed in [aeo-audit-2026-12-08.md](aeo-audit-2026-12-08.md).
- Internal: `README.md`, ADR 0027, 0051, 0052, 0081, `docs/release/tmdb-commercial-request.md`, memory notes on
  positioning and the plaidtv.com domain.
