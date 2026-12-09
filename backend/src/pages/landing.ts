/**
 * The product page at plaidtv.com/ (ADR 0081). Server-rendered, answer first, facts that can be checked in the apps:
 * answer engines and search quote what a page states, not what a script draws (docs/aeo-audit-2026-12-08.md).
 * Colors are the app's own tokens (Sources/Design/Theme.swift); screenshots are static files of the Pages project
 * (`site/public/img`, two widths each, exported from the 4K simulator captures), so they only load on plaidtv.com.
 */

import { brandMark, faviconLink } from './ui-kit.ts';
import { APP_ORIGIN, PUBLIC_ORIGIN } from '../shared.ts';
import { APP_STORE_URL, NO_HOSTING, appStoreLink, baseStyles, organization, siteFooter, siteNav } from './site-layout.ts';

type Screen = 'tv' | 'phone';
/** Folder of the exported screenshots: bump it with scripts/landing-images.sh, they are cached for a year. */
const IMAGE_VERSION = 'v2';
const SCREEN: Record<Screen, { widths: number[]; ratio: number; sizes: string }> = {
  tv: { widths: [640, 960, 1280, 1920], ratio: 1080 / 1920, sizes: '(min-width: 1200px) 1120px, 92vw' },
  phone: { widths: [300, 440, 660, 880], ratio: 2868 / 1320, sizes: '(min-width: 880px) 330px, 44vw' },
};
const image = (file: string, suffix: string) => `/img/${IMAGE_VERSION}/${file}-${suffix}`;
const srcset = (kind: Screen, file: string, ext: string) =>
  SCREEN[kind].widths.map((w) => `${image(file, `${w}.${ext}`)} ${w}w`).join(', ');

const DESCRIPTION =
  'Plaid TV est une app films et séries avec extensions pour Apple TV, iPhone et iPad : Top 10, où regarder, sagas ' +
  'dans l’ordre, calendrier et profils.';

const softwareApplication = {
  '@type': 'SoftwareApplication',
  name: 'Plaid TV',
  alternateName: ['Plaid : films et séries', 'PlaidTV', 'Plaid'],
  url: `${PUBLIC_ORIGIN}/`,
  applicationCategory: 'EntertainmentApplication',
  operatingSystem: 'iOS, iPadOS, tvOS',
  inLanguage: 'fr-FR',
  description: DESCRIPTION,
  screenshot: [`${PUBLIC_ORIGIN}${image('tv-accueil', '1920.jpg')}`, `${PUBLIC_ORIGIN}${image('iphone-fiche', '880.jpg')}`],
  offers: { '@type': 'Offer', price: '0', priceCurrency: 'EUR' },
  sameAs: [APP_STORE_URL],
  publisher: { '@id': organization['@id'] },
};

const structuredData = {
  '@context': 'https://schema.org',
  '@graph': [
    organization,
    { '@type': 'WebSite', '@id': `${PUBLIC_ORIGIN}/#website`, url: `${PUBLIC_ORIGIN}/`, name: 'Plaid TV', inLanguage: 'fr-FR', publisher: { '@id': organization['@id'] } },
    softwareApplication,
  ],
};

const faq: [string, string][] = [
  ['Plaid TV est-il gratuit ?', 'Oui. Le téléchargement et la formule Gratuit ne coûtent rien : un profil, une Apple TV, et toute la découverte (Top 10, fiches, recherche, sagas, calendrier). Pro et Ultra ajoutent des profils, des écrans et la synchronisation.'],
  ['Sur quels appareils fonctionne Plaid TV ?', 'Apple TV, iPhone et iPad, avec un même compte. Sur iPhone et iPad, la même app sert aux deux.'],
  ['Plaid TV héberge-t-il des films ?', 'Non. Plaid TV n’héberge ni ne fournit aucun contenu vidéo. Chaque fiche indique les plateformes de streaming où le titre est disponible. Les extensions de lecture sont optionnelles et relient des sources auxquelles vous avez légalement accès.'],
  ['Plaid TV remplace-t-il TV Time ?', 'Pour l’essentiel, oui : suivi de vos séries et films, prochains épisodes, calendrier des sorties et rappels le jour de la sortie, avec en plus une app Apple TV. Plaid TV n’importe pas l’export de TV Time et n’a pas de fil communautaire ni de réactions aux épisodes.'],
  ['Plaid TV a-t-il un lien avec Plaid Inc. ?', 'Non. Plaid TV (plaidtv.com) est une app française de films et séries. Elle n’a aucun lien avec Plaid Inc., la société de services financiers, ni avec les autres logiciels nommés Plaid, dont un serveur multimédia open source.'],
  ['Comment relier mon Apple TV à mon compte ?', `L’Apple TV affiche un QR code : scannez-le avec votre téléphone, connectez-vous, c’est fait. Sans QR code, ouvrez ${APP_ORIGIN.replace('https://', '')}/pair et saisissez le code affiché.`],
  ['Puis-je importer mon historique Letterboxd ?', 'Oui, sur iPhone et iPad. Les films importés affinent « Pourrait vous plaire ».'],
  ['Puis-je protéger le profil d’un enfant ?', 'Oui. Un profil peut porter un code à quatre chiffres, redemandé après 10 minutes hors de Plaid TV.'],
  ['D’où viennent les informations sur les films ?', 'Films, séries, casting et dates de sortie : TMDB. Plateformes où regarder : JustWatch.'],
];

const details: [string, string][] = [
  ['Un profil par personne', 'Chacun sa liste, sa progression et ses suggestions.'],
  ['Code à quatre chiffres', 'Pour le profil des enfants, redemandé après 10 minutes.'],
  ['Sans spoilers', 'Les épisodes pas encore vus restent floutés.'],
  ['Top Shelf', 'Vos titres en cours sur l’écran d’accueil de l’Apple TV.'],
  ['Épisode suivant', 'Avec un compte à rebours réglable de 5 à 30 secondes.'],
  ['Image juste', 'L’Apple TV s’adapte à la fréquence d’images du film.'],
];

/** A screenshot lit by a tiny blurred copy of itself, like a TV against a wall: AVIF, JPEG for older browsers. */
function screen(kind: Screen, file: string, alt: string, options: { eager?: boolean; sizes?: string } = {}): string {
  const { widths, ratio } = SCREEN[kind];
  const sizes = options.sizes || SCREEN[kind].sizes;
  const largest = widths[widths.length - 1];
  const loading = options.eager ? ' fetchpriority="high"' : ' loading="lazy"';
  return `<figure class="screen ${kind}">
    <img class="glow" src="${image(file, 'glow.jpg')}" width="32" height="${Math.round(32 * ratio)}" alt="" aria-hidden="true" decoding="async">
    <picture>
      <source type="image/avif" srcset="${srcset(kind, file, 'avif')}" sizes="${sizes}">
      <img class="shot" src="${image(file, `${widths[1]}.jpg`)}" srcset="${srcset(kind, file, 'jpg')}" sizes="${sizes}" width="${largest}" height="${Math.round(largest * ratio)}" alt="${alt}"${loading} decoding="async">
    </picture>
  </figure>`;
}

const styles = `
  /* Screens: the capture with a soft light behind it. */
  .screen { position: relative; isolation: isolate; }
  .screen picture { display: block; }
  .screen .glow { position: absolute; inset: 6% 4%; width: 92%; height: 88%; object-fit: cover; z-index: -1; filter: blur(48px) saturate(1.4); opacity: .55; }
  .screen .shot { position: relative; outline: 1px solid rgba(255,255,255,.1); outline-offset: -1px; box-shadow: 0 30px 80px -24px rgba(0,0,0,.9); }
  .screen.tv .shot { border-radius: clamp(10px, 1.4vw, 18px); }
  .screen.phone .shot { border-radius: 12.5% / 5.75%; }

  .hero { padding: clamp(56px, 10vw, 120px) 0 0; text-align: center; }
  .hero .eyebrow { margin-bottom: 18px; }
  .hero .lede { max-width: 38rem; margin: 22px auto 0; font-size: clamp(17px, 1.6vw, 20px); }
  .hero .actions { display: flex; flex-wrap: wrap; justify-content: center; align-items: center; gap: 14px 20px; margin-top: 34px; }
  .hero .actions small { color: var(--tertiary); font-size: 14px; }
  .stage { position: relative; margin: clamp(56px, 8vw, 96px) auto 0; width: min(100%, 70rem); padding-bottom: 6%; }
  .stage .phone { position: absolute; right: -3%; bottom: 0; width: 21%; }

  .statement { padding: clamp(96px, 16vw, 200px) 0; }
  .statement p { max-width: 56rem; font-size: clamp(1.75rem, 4vw, 3rem); line-height: 1.15; letter-spacing: -0.03em; font-weight: 600; color: var(--tertiary); }
  .statement p span { color: var(--text); }

  .feature { padding: clamp(64px, 10vw, 140px) 0; }
  .feature-grid { display: grid; grid-template-columns: minmax(0, 4fr) minmax(0, 7fr); gap: clamp(40px, 6vw, 96px); align-items: center; }
  .feature.flip .feature-grid { grid-template-columns: minmax(0, 7fr) minmax(0, 4fr); }
  .feature.flip .copy { order: 2; }
  .feature .h-section { margin: 12px 0 20px; }
  .feature .copy p + p { margin-top: 14px; }
  .phones { display: flex; justify-content: center; gap: 6%; }
  .phones .phone { width: 46%; }
  .phones .phone + .phone { margin-top: 14%; }
  .phones.single { position: relative; }
  .phones.single .phone { width: min(56%, 300px); }
  .banner { position: absolute; top: 16%; left: 50%; translate: -50% 0; width: min(92%, 380px); display: flex; gap: 12px; align-items: center; padding: 12px 14px; border-radius: 22px; background: rgba(48,48,48,.72); backdrop-filter: blur(24px) saturate(180%); -webkit-backdrop-filter: blur(24px) saturate(180%); box-shadow: 0 0 0 1px rgba(255,255,255,.12), 0 24px 48px -12px rgba(0,0,0,.7); font-size: 15px; line-height: 1.3; text-align: left; }
  .banner .brand-mark { width: 38px; height: 38px; flex: none; border-radius: 9px; overflow: hidden; }
  .banner .brand-mark svg { display: block; width: 100%; height: 100%; }
  .banner > div { min-width: 0; flex: 1; }
  .banner p { color: var(--secondary); }
  .banner .banner-title { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  .banner .banner-head { display: flex; justify-content: space-between; font-size: 13px; color: var(--tertiary); }
  .banner .banner-head span:first-child { text-transform: uppercase; letter-spacing: .02em; }
  .banner .banner-title { color: var(--text); font-weight: 600; }
  .composite { position: relative; padding-bottom: 8%; }
  .composite .phone { position: absolute; left: -5%; bottom: 0; width: 25%; }

  .details { padding: clamp(64px, 10vw, 140px) 0; }
  .details-grid { display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); gap: 0 clamp(24px, 4vw, 48px); margin-top: 48px; list-style: none; }
  .details-grid li { padding: 22px 0 28px; border-top: 1px solid var(--hairline); }
  .details-grid strong { display: block; font-size: 17px; font-weight: 600; margin-bottom: 4px; }
  .details-grid span { color: var(--secondary); font-size: 15px; }

  .split { padding: clamp(64px, 9vw, 120px) 0; }
  .split-grid { display: grid; grid-template-columns: minmax(0, 4fr) minmax(0, 7fr); gap: clamp(32px, 6vw, 96px); align-items: start; }
  .split-grid > header { position: sticky; top: 96px; }
  .split-grid > header p { margin-top: 12px; }

  .changelog time { display: block; font-weight: 600; margin-bottom: 8px; }

  .final { padding: clamp(96px, 14vw, 180px) 0 clamp(64px, 8vw, 96px); text-align: center; overflow: hidden; }
  .final .h-section { margin-bottom: 32px; }

  @media (max-width: 880px) {
    .feature-grid, .feature.flip .feature-grid, .split-grid { grid-template-columns: minmax(0, 1fr); }
    .feature.flip .copy { order: 0; }
    .split-grid > header { position: static; }
    .details-grid { grid-template-columns: minmax(0, 1fr); }
    .stage .phone { width: 26%; right: -1%; }
  }

  /* Motion: sections below the fold settle in as they arrive, hidden only once the script runs. */
  /* The hero never animates: it holds the largest paint, and hiding it delays the page for people and crawlers. */
  @media (prefers-reduced-motion: no-preference) {
    .js [data-reveal] { opacity: 0; translate: 0 24px; transition: opacity 700ms var(--ease-out), translate 700ms var(--ease-out); }
    .js [data-reveal].is-in { opacity: 1; translate: 0 0; }
    /* The reminder lands a beat after its phone, as a real one would. */
    .js [data-reveal] .banner { opacity: 0; translate: -50% -16px; scale: 0.96; transition: opacity 500ms var(--ease-out) 350ms, translate 500ms var(--ease-out) 350ms, scale 500ms var(--ease-out) 350ms; }
    .js [data-reveal].is-in .banner { opacity: 1; translate: -50% 0; scale: 1; }
  }
  @media (prefers-reduced-motion: reduce) {
    .js [data-reveal] { opacity: 0; transition: opacity 400ms ease; }
    .js [data-reveal].is-in { opacity: 1; }
  }`;

const plansTable = `
  <table>
    <thead><tr><th scope="col"><span class="visually-hidden">Inclus</span></th><th scope="col">Gratuit</th><th scope="col">Pro</th><th scope="col"><small>Famille</small> Ultra</th></tr></thead>
    <tbody>
      <tr><th scope="row">Profils</th><td>1</td><td>3</td><td>6</td></tr>
      <tr><th scope="row">Appareils Apple</th><td>1</td><td>3</td><td>Sans limite pour un foyer</td></tr>
      <tr><th scope="row">Liste et lecture synchronisées</th><td class="no">non</td><td class="yes"><span class="visually-hidden">oui</span></td><td class="yes"><span class="visually-hidden">oui</span></td></tr>
      <tr><th scope="row">Top 10, fiches, sagas, calendrier</th><td class="yes"><span class="visually-hidden">oui</span></td><td class="yes"><span class="visually-hidden">oui</span></td><td class="yes"><span class="visually-hidden">oui</span></td></tr>
    </tbody>
  </table>`;

const body = `
${siteNav([['/extensions/', 'Extensions'], ['#tv-time', 'TV Time'], ['#formules', 'Formules'], ['#questions', 'Questions']], 'home-nav')}

<main>
  <header class="hero">
    <div class="container">
      <p class="eyebrow">Plaid TV · films et séries</p>
      <h1 class="display h-hero">Ce soir, on regarde quoi&nbsp;?</h1>
      <p class="lede muted">Plaid TV est une app films et séries avec extensions pour Apple TV, iPhone et iPad. Elle
        montre le Top 10 du jour, où regarder chaque titre et les prochaines sorties de vos séries, lit les vidéos de vos
        propres sources grâce aux extensions, avec un profil par membre du foyer.</p>
      <div class="actions">
        <a class="button button-large" href="${appStoreLink('home-hero')}">Télécharger sur l’App Store</a>
        <small>Gratuit · Apple TV, iPhone et iPad</small>
      </div>
      <div class="stage">
        ${screen('tv', 'tv-accueil', 'Accueil de Plaid TV sur Apple TV : un film à la une et le Top 10 des films du jour', { eager: true, sizes: '(min-width: 1200px) 1120px, 92vw' })}
        ${screen('phone', 'iphone-accueil', 'Accueil de Plaid TV sur iPhone avec le Top 10 des films du jour', { eager: true, sizes: '(min-width: 880px) 240px, 26vw' })}
      </div>
    </div>
  </header>

  <section class="statement" aria-label="En bref">
    <div class="container">
      <p data-reveal><span>Le Top 10 du jour.</span> Où regarder chaque titre. <span>Vos séries, à la date près.</span>
        Les sagas dans l’ordre. <span>Et chacun sa liste.</span></p>
    </div>
  </section>

  <section class="feature">
    <div class="container feature-grid">
      <div class="copy" data-reveal>
        <p class="eyebrow">Chaque soir</p>
        <h2 class="display h-section">Trouvez en une minute.</h2>
        <p class="muted">Top 10 du jour, films et séries populaires par genre, sorties récentes. La recherche comprend
          les titres, les acteurs, les réalisateurs et les studios, et <strong>corrige les fautes de frappe</strong>.</p>
        <p class="muted">Chaque fiche montre le casting, les saisons, la bande-annonce et <strong>les plateformes de
          streaming</strong> où le titre est disponible. Vos « J’aime » et vos titres déjà vus affinent « Pourrait vous plaire ».</p>
      </div>
      <div class="phones" data-reveal>
        ${screen('phone', 'iphone-fiche', 'Fiche d’un film dans Plaid TV sur iPhone : note, durée, genres, bouton Lecture et résumé')}
        ${screen('phone', 'iphone-accueil', 'Top 10 des films du jour et plateformes de streaming dans Plaid TV sur iPhone')}
      </div>
    </div>
  </section>

  <section class="feature flip">
    <div class="container feature-grid">
      <div class="copy" data-reveal>
        <p class="eyebrow">Sagas</p>
        <h2 class="display h-section">Chaque saga dans l’ordre.</h2>
        <p class="muted">Ordre de sortie ou ordre de l’histoire, d’une touche de la télécommande. Les films et séries
          primés et les filmographies des acteurs se parcourent de la même façon.</p>
        <p class="muted"><a href="/sagas/">Star Wars, Marvel, Harry Potter… toutes les sagas dans l’ordre</a></p>
      </div>
      <div data-reveal>${screen('tv', 'tv-saga', 'Page d’une saga dans Plaid TV sur Apple TV, films rangés dans l’ordre de sortie ou de l’histoire', { sizes: '(min-width: 1200px) 720px, (min-width: 880px) 58vw, 92vw' })}</div>
    </div>
  </section>

  <section class="feature">
    <div class="container feature-grid">
      <div class="copy" data-reveal>
        <p class="eyebrow">Calendrier</p>
        <h2 class="display h-section">Vos sorties, jour par jour.</h2>
        <p class="muted">Ma liste s’ouvre sur « Prochains épisodes » : <strong>les épisodes des 30 prochains jours</strong>
          de chaque série suivie. Le calendrier montre les dates de toute votre bibliothèque, films et épisodes, jusqu’à 120 titres.</p>
      </div>
      <div class="composite" data-reveal>
        ${screen('tv', 'tv-calendrier', 'Calendrier des sorties de Plaid TV sur Apple TV : un mois en grille et le détail du jour', { sizes: '(min-width: 1200px) 720px, (min-width: 880px) 58vw, 92vw' })}
        ${screen('phone', 'iphone-ma-liste', 'Ma liste dans Plaid TV sur iPhone avec les prochains épisodes des séries suivies', { sizes: '(min-width: 880px) 180px, 24vw' })}
      </div>
    </div>
  </section>

  <section class="feature flip">
    <div class="container feature-grid">
      <div class="copy" data-reveal>
        <p class="eyebrow">Notifications</p>
        <h2 class="display h-section">Prévenu le jour même.</h2>
        <p class="muted">Sur iPhone et iPad, un rappel arrive <strong>à 9 h le jour d’un nouvel épisode</strong> ou de la
          sortie d’un film, réglable titre par titre. Rien d’autre, sauf si vous le demandez.</p>
      </div>
      <div class="phones single" data-reveal>
        ${screen('phone', 'iphone-notifications', 'Réglages des notifications de Plaid TV sur iPhone, série par série', { sizes: '(min-width: 880px) 300px, 52vw' })}
        <div class="banner" role="img" aria-label="Exemple de rappel Plaid TV : nouvel épisode des Simpson aujourd’hui">
          ${brandMark}
          <div><p class="banner-head"><span>Plaid</span><span>9:00</span></p>
          <p class="banner-title">Les Simpson</p><p>Nouvel épisode aujourd’hui · S38E10</p></div>
        </div>
      </div>
    </div>
  </section>

  <section class="details">
    <div class="container">
      <h2 class="display h-section" data-reveal>Pensé pour le salon.</h2>
      <ul class="details-grid" data-reveal>
        ${details.map(([t, d]) => `<li><strong>${t}</strong><span>${d}</span></li>`).join('\n        ')}
      </ul>
    </div>
  </section>

  <section class="split" id="sources">
    <div class="container split-grid">
      <header data-reveal>
        <h2 class="display h-small">Vos sources, sur grand écran.</h2>
        <p class="muted">Les extensions de lecture relient vos propres sources vidéo à Plaid TV, depuis l’App Store,
          sans ordinateur ni réinstallation.</p>
      </header>
      <div class="muted" data-reveal>
        <p>Ajoutez l’adresse d’une extension dans votre espace compte ou dans l’app iPhone : elle arrive sur toutes vos
          Apple TV, votre iPhone et votre iPad. Plaid TV interroge vos extensions en même temps, choisit la meilleure
          source que votre écran sait lire et la lance en un clic. Les fichiers MKV, le son DTS et TrueHD et les
          sous-titres intégrés sont pris en charge.</p>
        <p class="note">${NO_HOSTING}</p>
        <p style="margin-top:20px"><a class="button button-quiet button-large" href="/extensions/">Les extensions en détail</a></p>
      </div>
    </div>
  </section>

  <section class="split" id="tv-time">
    <div class="container split-grid">
      <header data-reveal>
        <h2 class="display h-small">Vous utilisiez TV Time&nbsp;?</h2>
        <p class="muted">TV Time a fermé le 15 juillet 2026 (<a href="https://techcrunch.com/2026/07/02/popular-tv-tracking-app-tv-time-is-shutting-down-as-company-focuses-on-ai">TechCrunch</a>).</p>
      </header>
      <div data-reveal>
        <table>
          <thead><tr><th scope="col"><span class="visually-hidden">Fonction</span></th><th scope="col">Plaid TV</th></tr></thead>
          <tbody>
            <tr><th scope="row">Suivre ses séries et ses films</th><td class="yes"><span class="visually-hidden">oui</span></td></tr>
            <tr><th scope="row">Prochains épisodes et calendrier des sorties</th><td class="yes"><span class="visually-hidden">oui</span></td></tr>
            <tr><th scope="row">Rappel le jour de la sortie (iPhone, iPad)</th><td class="yes"><span class="visually-hidden">oui</span></td></tr>
            <tr><th scope="row">Où regarder chaque titre</th><td class="yes"><span class="visually-hidden">oui</span></td></tr>
            <tr><th scope="row">App Apple TV et profils du foyer</th><td class="yes"><span class="visually-hidden">oui</span></td></tr>
            <tr><th scope="row">Import de l’export TV Time</th><td class="no">non</td></tr>
            <tr><th scope="row">Réactions et communauté</th><td class="no">non</td></tr>
          </tbody>
        </table>
        <p class="note">L’historique de films peut s’importer depuis Letterboxd, sur iPhone et iPad.
          <a href="/alternative-tv-time/">Remplacer TV Time, pas à pas</a>.</p>
      </div>
    </div>
  </section>

  <section class="split" id="formules">
    <div class="container split-grid">
      <header data-reveal>
        <h2 class="display h-small">Formules</h2>
        <p class="muted">Gratuit au téléchargement. Pro et Ultra pour tout le foyer, sur tous vos écrans.</p>
      </header>
      <div data-reveal>
        ${plansTable}
        <p class="note">Pro et Ultra existent en mensuel ou en annuel, avec 7 jours gratuits sur l’annuel ; Ultra existe
          aussi à vie. L’espace compte reste accessible depuis un navigateur avec toutes les formules. Les prix sont
          affichés dans l’App Store et dans l’app.</p>
      </div>
    </div>
  </section>

  <section class="split" id="questions">
    <div class="container split-grid">
      <header data-reveal>
        <h2 class="display h-small">Questions fréquentes</h2>
        <p class="muted">Ce qu’on nous demande avant d’installer Plaid TV.</p>
      </header>
      <div data-reveal>
        ${faq.map(([q, a]) => `<details><summary>${q}</summary><p>${a}</p></details>`).join('\n        ')}
      </div>
    </div>
  </section>

  <section class="split" id="nouveautes">
    <div class="container split-grid">
      <header data-reveal><h2 class="display h-small">Nouveautés</h2><p class="muted"><a href="/nouveautes/">Toutes les versions</a></p></header>
      <div class="changelog muted" data-reveal>
        <time datetime="2026-12-08">8 décembre 2026 · iPhone et iPad 1.3, Apple TV 1.4</time>
        <p>Recherche qui comprend les fautes de frappe, calendrier des sorties, rappels le jour d’un nouvel épisode
          (iPhone et iPad), choix de la source plus clair, « Épisode suivant » avec compte à rebours, sous-titres
          décalables, profils protégés par un code, épisodes floutés contre les spoilers. Sur iPhone : AirPlay envoie
          l’image du film. Sur Apple TV : fréquence d’images adaptée au film.</p>
      </div>
    </div>
  </section>

  <section class="final">
    <div class="container">
      <h2 class="display h-section" data-reveal>Votre prochaine soirée<br>commence ici.</h2>
      <a class="button button-large" href="${appStoreLink('home-final')}" data-reveal>Télécharger Plaid TV</a>
    </div>
  </section>
</main>

${siteFooter}

<script>
  (function () {
    var items = document.querySelectorAll('[data-reveal]');
    if (!('IntersectionObserver' in window)) { items.forEach(function (el) { el.classList.add('is-in'); }); return; }
    var observer = new IntersectionObserver(function (entries) {
      entries.forEach(function (entry) {
        if (!entry.isIntersecting) return;
        entry.target.classList.add('is-in');
        observer.unobserve(entry.target);
      });
    }, { rootMargin: '0px 0px -12% 0px' });
    items.forEach(function (el) { observer.observe(el); });
  })();
</script>`;

export const landingPage = `<!DOCTYPE html>
<html lang="fr">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<meta name="theme-color" content="#141414">
<meta name="color-scheme" content="dark">
<title>Plaid TV : films et séries pour Apple TV, iPhone et iPad</title>
<meta name="description" content="${DESCRIPTION}">
<link rel="canonical" href="${PUBLIC_ORIGIN}/">
<meta property="og:type" content="website">
<meta property="og:site_name" content="Plaid TV">
<meta property="og:title" content="Plaid TV : films et séries pour Apple TV, iPhone et iPad">
<meta property="og:description" content="${DESCRIPTION}">
<meta property="og:url" content="${PUBLIC_ORIGIN}/">
<meta property="og:image" content="${PUBLIC_ORIGIN}${image('tv-accueil', '1280.jpg')}">
<meta property="og:image:width" content="1280">
<meta property="og:image:height" content="720">
<meta property="og:locale" content="fr_FR">
<meta name="twitter:card" content="summary_large_image">
<meta name="apple-itunes-app" content="app-id=6834354595">
${faviconLink}
<link rel="preload" as="image" type="image/avif" imagesrcset="${srcset('tv', 'tv-accueil', 'avif')}" imagesizes="${SCREEN.tv.sizes}" fetchpriority="high">
<script type="application/ld+json">${JSON.stringify(structuredData)}</script>
<script>
  // Stripe returns and old bookmarks still aim at plaidtv.com/#compte: they belong to the portal.
  if (/^#(apercu|profils|appareils|extensions|compte)$/.test(location.hash) || /[?&]billing=/.test(location.search)) {
    location.replace('${APP_ORIGIN}/' + location.search + location.hash);
  }
  document.documentElement.classList.add('js');
</script>
<style>${baseStyles}${styles}</style>
</head>
<body>
${body}
</body>
</html>`;
