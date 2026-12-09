/**
 * Comparison pages and the Apple TV apps roundup (ADR 0088, brief §5.4). Only facts checked on 2026-12-09, each with
 * its source; a row neither side can prove is left out rather than guessed. Fair verdicts: say when the other app is
 * the better choice. Never name an add-on player (brief R1, R2).
 */

import type { SitePage } from './site-pages.ts';
import { NO_HOSTING, cta, yes } from './site-layout.ts';

const CHECKED = '2026-12-09';
const no = '<td class="no">non</td>';
const cell = (text: string) => `<td>${text}</td>`;
const source = (label: string, url: string) => `<a href="${url}">${label}</a>`;

const SRC = {
  infuseProfiles: source('Swiftly Player', 'https://swiftlyplayer.com/blog/best-jellyfin-client-apple-tv/'),
  infuseShares: source('Softwr', 'https://www.softwr.com/software/infuse'),
  infuseCloud: source('heise', 'https://www.heise.de/en/news/tvOS-and-more-Infuse-video-app-streams-from-iCloud-10500008.html'),
  plexRemote: source('Yahoo Tech', 'https://tech.yahoo.com/streaming/articles/plex-getting-steep-price-hike-074102135.html'),
  plexLifetime: source('AppleInsider', 'https://appleinsider.com/articles/26/05/19/ludicrous-plex-lifetime-pass-increase-to-74999-is-too-expensive-for-watching-your-owned-media'),
  justwatchTv: source('JustWatch', 'https://support.justwatch.com/article/justwatch-apps-for-tvs'),
  justwatchStore: source('App Store', 'https://apps.apple.com/us/app/justwatch-movies-tv-shows/id979227482'),
  appleProfiles: source('Apple', 'https://support.apple.com/guide/tv/atvb457e13ae/tvos'),
  appleNoAccount: source('9to5Mac', 'https://9to5mac.com/2025/11/07/tvos-26-2-has-two-new-features-coming-for-apple-tv-4k-users/'),
};

function table(other: string, rows: [string, string, string][]): string {
  return `<div class="scroll"><table class="facts compare">
    <thead><tr><th scope="col"><span class="visually-hidden">Critère</span></th><th scope="col">Plaid TV</th><th scope="col">${other}</th></tr></thead>
    <tbody>
      ${rows.map(([label, plaid, them]) => `<tr><th scope="row">${label}</th>${plaid}${them}</tr>`).join('\n      ')}
    </tbody>
  </table></div>
  <p class="note">Faits vérifiés le 9 décembre 2026. Une ligne sans source sûre des deux côtés n’est pas affichée.</p>`;
}

const infuse: SitePage = {
  path: '/comparatif/infuse/',
  title: 'Plaid TV ou Infuse sur Apple TV ? | Plaid TV',
  description: 'Plaid TV ou Infuse sur Apple TV : vos fichiers sur un NAS, ou découvrir, suivre vos séries et lire vos extensions. Comparatif factuel et daté.',
  h1: 'Plaid TV ou Infuse sur Apple TV ?',
  lead:
    'Infuse lit vos propres fichiers : NAS, partages réseau, cloud et serveurs Plex, Jellyfin ou Emby. Plaid TV aide à ' +
    'choisir quoi regarder, suit vos séries pour tout le foyer et lit les sources de vos extensions. Vos films sont sur ' +
    'un disque : Infuse. Vous partez du catalogue : Plaid TV. Les deux s’installent sans conflit.',
  updated: CHECKED,
  crumb: 'Plaid TV ou Infuse',
  body: `
  <h2>En bref</h2>
  <p><strong>Choisissez Infuse</strong> si votre vidéothèque est sur un NAS, un partage réseau, un cloud ou un serveur
    multimédia. <strong>Choisissez Plaid TV</strong> pour le Top 10 du jour, les plateformes où regarder, les sagas dans
    l’ordre, le calendrier des sorties et les extensions.</p>

  <h2>Comparatif</h2>
  ${table('Infuse', [
    ['App Apple TV', yes, yes],
    ['Lit le MKV et le son DTS', yes, cell(`oui (${SRC.infuseProfiles})`)],
    ['Parcourt un NAS ou un partage réseau', no, cell(`oui (${SRC.infuseShares})`)],
    ['Serveurs Plex, Jellyfin, Emby', no, cell(`oui (${SRC.infuseProfiles})`)],
    ['Extensions de lecture', yes, no],
    ['Profils', cell('1 à 6, avec code'), cell(`oui depuis la version 8.2, liés aux profils de l’Apple TV (${SRC.infuseProfiles})`)],
    ['Top 10, sagas dans l’ordre, calendrier des sorties', yes, no],
  ])}

  <h2>Qui choisit quoi</h2>
  <ul>
    <li>Une collection de films rippés sur un NAS : Infuse, qui la range et la lit sans serveur.</li>
    <li>Un foyer qui veut savoir quoi regarder ce soir et ne rater aucun épisode : Plaid TV.</li>
    <li>Les deux usages : installez les deux, ils ne se gênent pas.</li>
  </ul>
  <p>${NO_HOSTING}</p>
  ${cta('comparatif-infuse')}`,
  faq: [
    ['Plaid TV lit-il mes fichiers sur un NAS ?', 'Non. Plaid TV lit les sources de vos extensions et ne parcourt pas les disques réseau. Pour un NAS, Infuse convient mieux.'],
    ['Infuse montre-t-il le Top 10 ou les sagas dans l’ordre ?', 'Non : Infuse range et lit votre propre vidéothèque. Plaid TV part du catalogue des films et séries.'],
    ['Peut-on utiliser les deux ?', 'Oui, ce sont deux apps indépendantes de l’App Store.'],
  ],
};

const plex: SitePage = {
  path: '/comparatif/plex/',
  title: 'Plaid TV ou Plex sur Apple TV ? | Plaid TV',
  description: 'Plaid TV ou Plex sur Apple TV : un serveur à la maison et un Plex Pass hors du réseau, ou des extensions sans serveur. Comparatif daté.',
  h1: 'Plaid TV ou Plex sur Apple TV ?',
  lead:
    'Plex diffuse vos fichiers depuis un serveur que vous faites tourner chez vous ; depuis avril 2025, les regarder hors ' +
    'de chez vous demande un abonnement. Plaid TV n’a pas de serveur : l’app lit les sources de vos extensions, montre ' +
    'où regarder chaque titre et suit vos séries pour tout le foyer.',
  updated: CHECKED,
  crumb: 'Plaid TV ou Plex',
  body: `
  <h2>En bref</h2>
  <p><strong>Choisissez Plex</strong> si vous avez déjà une vidéothèque et un ordinateur ou un NAS allumé en
    permanence. <strong>Choisissez Plaid TV</strong> si vous ne voulez rien installer d’autre que l’app.</p>

  <h2>Comparatif</h2>
  ${table('Plex', [
    ['App Apple TV', yes, yes],
    ['Serveur à installer chez vous', cell('non'), cell('oui, pour vos propres fichiers')],
    ['Hors de chez vous', cell('rien à payer en plus pour les extensions'), cell(`Plex Pass ou Remote Watch Pass depuis avril 2025 (${SRC.plexRemote})`)],
    ['Extensions de lecture', yes, no],
    ['Profils', cell('1 à 6, avec code'), cell('oui')],
  ])}

  <h2>Le coût de Plex en 2026</h2>
  <p>Regarder chez soi reste gratuit. Hors du réseau de la maison, le propriétaire du serveur a besoin d’un Plex Pass,
    ou chaque spectateur d’un Remote Watch Pass (${SRC.plexRemote}). Le Plex Pass à vie est passé à 749,99 $ en
    juillet 2026 (${SRC.plexLifetime}).</p>
  <p>${NO_HOSTING}</p>
  ${cta('comparatif-plex')}`,
  faq: [
    ['Faut-il un serveur pour Plaid TV ?', 'Non. Plaid TV s’installe depuis l’App Store et interroge vos extensions directement.'],
    ['Plex est-il gratuit ?', 'Chez vous, oui. Hors de chez vous, la lecture de vos fichiers demande un Plex Pass ou un Remote Watch Pass depuis avril 2025.'],
    ['Plaid TV peut-il lire ma bibliothèque Plex ?', 'Non. Pour une bibliothèque Plex, gardez l’app Plex ou un lecteur compatible.'],
  ],
};

const justwatch: SitePage = {
  path: '/comparatif/justwatch/',
  title: 'Plaid TV ou JustWatch sur Apple TV ? | Plaid TV',
  description: 'Plaid TV ou JustWatch sur Apple TV : savoir où regarder un film, ou aussi suivre ses séries en famille et lire ses extensions. Comparatif daté.',
  h1: 'Plaid TV ou JustWatch sur Apple TV ?',
  lead:
    'JustWatch indique sur quelle plateforme regarder un film ou une série. Plaid TV affiche ces mêmes données de ' +
    'disponibilité, fournies par JustWatch, et y ajoute un profil par membre du foyer, les sagas dans l’ordre, le ' +
    'calendrier des sorties avec rappels et la lecture de vos extensions.',
  updated: CHECKED,
  crumb: 'Plaid TV ou JustWatch',
  body: `
  <h2>En bref</h2>
  <p><strong>Choisissez JustWatch</strong> pour comparer les plateformes et les prix de location sur tous vos appareils.
    <strong>Choisissez Plaid TV</strong> pour décider quoi regarder en famille sur l’Apple TV et suivre vos séries.</p>

  <h2>Comparatif</h2>
  ${table('JustWatch', [
    ['App Apple TV', yes, cell(`oui (${SRC.justwatchTv})`)],
    ['Où regarder chaque titre', cell('oui, données JustWatch'), yes],
    ['Liste de titres à voir', yes, cell(`oui (${SRC.justwatchStore})`)],
    ['Rappel le jour d’un nouvel épisode (iPhone, iPad)', yes, cell('—')],
    ['Profils du foyer avec code', yes, cell('—')],
    ['Sagas dans l’ordre', yes, no],
    ['Extensions de lecture', yes, no],
  ])}

  <h2>Bon à savoir</h2>
  <p>JustWatch a annoncé en octobre 2026 son propre service de streaming, JustWatch TV
    (${source('Wikipédia', 'https://en.wikipedia.org/wiki/JustWatch')}). Plaid TV n’en est pas partenaire : l’app affiche
    les données de disponibilité de JustWatch sur chaque fiche.</p>
  ${cta('comparatif-justwatch')}`,
  faq: [
    ['D’où viennent les plateformes affichées par Plaid TV ?', 'De JustWatch. Plaid TV les affiche sur chaque fiche, pour la France.'],
    ['JustWatch a-t-il une app Apple TV ?', 'Oui, un guide de streaming qui ouvre l’app du service choisi.'],
    ['Plaid TV remplace-t-il JustWatch ?', 'Pour savoir où regarder sur l’Apple TV, oui. Pour comparer les prix de location sur le web, JustWatch reste plus complet.'],
  ],
};

const appleTvApp: SitePage = {
  path: '/comparatif/app-tv-apple/',
  title: 'Plaid TV ou l’app TV d’Apple ? | Plaid TV',
  description: 'Plaid TV ou l’app TV d’Apple pour suivre vos séries sur Apple TV : profils, liste, sagas, calendrier des sorties, extensions. Comparatif daté.',
  h1: 'Plaid TV ou l’app TV d’Apple ?',
  lead:
    'L’app TV d’Apple réunit vos abonnements, Apple TV+ et les achats de films, avec des profils depuis tvOS 26. Plaid TV ' +
    'ne vend rien : elle aide à choisir quoi regarder, suit vos séries jusqu’à la date de chaque épisode, range les sagas ' +
    'dans l’ordre et lit vos extensions. Les deux se complètent.',
  updated: CHECKED,
  crumb: 'Plaid TV ou l’app TV',
  body: `
  <h2>En bref</h2>
  <p><strong>Gardez l’app TV</strong> pour Apple TV+, les achats et locations et la reprise dans les apps partenaires.
    <strong>Ajoutez Plaid TV</strong> pour les sagas dans l’ordre, le calendrier de vos séries, les rappels et vos
    extensions.</p>

  <h2>Comparatif</h2>
  ${table('App TV d’Apple', [
    ['Installée sur l’Apple TV', cell('App Store, gratuite'), cell('oui, d’origine')],
    ['Profils avec code', yes, cell(`oui (${SRC.appleProfiles})`)],
    ['Profil enfant filtré par âge', no, cell(`oui (${SRC.appleProfiles})`)],
    ['Achat et location de films', no, yes],
    ['Sagas dans l’ordre de l’histoire', yes, no],
    ['Calendrier des sorties de vos séries', yes, cell('—')],
    ['Lit le MKV, extensions de lecture', yes, no],
  ])}

  <h2>Les profils de tvOS 26</h2>
  <p>Depuis tvOS 26, chaque profil de l’app TV a son historique, ses recommandations et sa liste, et peut être protégé
    par un code (${SRC.appleProfiles}). tvOS 26.2 permet de créer un profil sans compte Apple, pour un invité ou un
    enfant (${SRC.appleNoAccount}). Les profils de Plaid TV sont propres à l’app et se partagent entre l’Apple TV,
    l’iPhone et l’iPad du foyer.</p>
  ${cta('comparatif-app-tv')}`,
  faq: [
    ['Plaid TV remplace-t-il l’app TV d’Apple ?', 'Non, il la complète : l’app TV garde Apple TV+, les achats et les locations.'],
    ['Plaid TV filtre-t-il les contenus pour les enfants ?', 'Non. Plaid TV protège les profils par un code. Pour un filtre par âge, utilisez les profils enfant de tvOS.'],
    ['L’app TV lit-elle le MKV ?', 'Non. Plaid TV lit le MKV, le DTS et les sous-titres PGS grâce à son propre lecteur.'],
  ],
};

interface RoundupApp { name: string; ours?: boolean; best: string; price: string; note: string; link?: string }
const ROUNDUP: RoundupApp[] = [
  { name: 'Plaid TV', ours: true, best: 'Choisir quoi regarder en famille, suivre ses séries, lire ses extensions', price: 'Gratuit, abonnements Pro et Ultra', note: 'Top 10 du jour, où regarder, sagas dans l’ordre, calendrier des sorties, profils avec code.', link: '/' },
  { name: 'L’app TV d’Apple', best: 'Apple TV+, achats et locations', price: 'Gratuite, installée d’origine', note: 'Profils avec code et profils enfant filtrés par âge depuis tvOS 26.', link: '/comparatif/app-tv-apple/' },
  { name: 'Infuse', best: 'Lire ses fichiers d’un NAS, d’un cloud ou d’un serveur', price: 'Gratuite, abonnement Pro', note: 'Lit le MKV et se connecte à Plex, Jellyfin et Emby.', link: '/comparatif/infuse/' },
  { name: 'Plex', best: 'Diffuser sa vidéothèque depuis un serveur à la maison', price: 'Gratuite chez soi, Plex Pass hors de chez soi', note: 'Demande un serveur allumé en permanence.', link: '/comparatif/plex/' },
  { name: 'JustWatch', best: 'Savoir sur quelle plateforme regarder un titre', price: 'Gratuite', note: 'Guide de streaming qui ouvre l’app du service.', link: '/comparatif/justwatch/' },
  { name: 'VLC', best: 'Lire un fichier ou un partage réseau sans compte', price: 'Gratuite et libre', note: 'Lecteur généraliste, sans catalogue ni suivi.' },
  { name: 'Swiftfin', best: 'Regarder un serveur Jellyfin', price: 'Gratuite et libre', note: 'Client Jellyfin officiel, demande un serveur Jellyfin.' },
];

const roundup: SitePage = {
  path: '/meilleures-apps-apple-tv/',
  title: 'Meilleures apps films et séries pour Apple TV | Plaid TV',
  description: `${ROUNDUP.length} apps films et séries pour Apple TV en décembre 2026 : à quoi sert chacune, son prix et pour qui. Plaid TV inclus, signalé comme le nôtre.`,
  h1: 'Les meilleures apps films et séries pour Apple TV',
  lead:
    `Il n’y a pas une meilleure app pour l’Apple TV, mais une par usage. Voici ${ROUNDUP.length} apps de l’App Store, ` +
    'classées par ce qu’elles font le mieux : choisir quoi regarder, lire ses fichiers, diffuser un serveur ou trouver ' +
    'une plateforme. Plaid TV est notre app : elle est signalée comme telle.',
  updated: CHECKED,
  crumb: 'Meilleures apps Apple TV',
  kind: 'Article',
  body: `
  <div class="scroll"><table class="facts compare">
    <thead><tr><th scope="col">App</th><th scope="col">Idéale pour</th><th scope="col">Prix</th></tr></thead>
    <tbody>
      ${ROUNDUP.map((app) => `<tr><th scope="row">${app.link ? `<a href="${app.link}">${app.name}</a>` : app.name}${app.ours ? ' <small class="ours">notre app</small>' : ''}</th><td>${app.best}</td><td>${app.price}</td></tr>`).join('\n      ')}
    </tbody>
  </table></div>

  ${ROUNDUP.map((app) => `<h2>${app.name}${app.ours ? ' (notre app)' : ''}</h2>
  <p><strong>Idéale pour :</strong> ${app.best.charAt(0).toLowerCase()}${app.best.slice(1)}. ${app.note} <em>${app.price}.</em></p>`).join('\n  ')}

  <h2>Comment nous avons choisi</h2>
  <p>Des apps de l’App Store de l’Apple TV, utilisables en France, connues pour leur usage. Les faits sont
    vérifiés à la date de la page ; les comparatifs détaillés donnent leurs sources.</p>
  ${cta('meilleures-apps')}`,
  faq: [
    ['Quelle est la meilleure app pour lire des MKV sur Apple TV ?', 'Infuse ou VLC pour vos fichiers ; Plaid TV pour les sources de vos extensions. L’app TV d’Apple ne lit pas le MKV.'],
    ['Quelle app pour savoir quoi regarder ce soir sur Apple TV ?', 'Plaid TV (notre app) montre le Top 10 du jour et où regarder chaque titre ; JustWatch indique les plateformes.'],
    ['Faut-il un serveur pour regarder ses films sur Apple TV ?', 'Pour Plex ou Swiftfin, oui. Infuse et VLC lisent un partage réseau sans serveur multimédia ; Plaid TV n’en demande aucun.'],
  ],
};

export const COMPARE_PAGES: SitePage[] = [roundup, infuse, plex, justwatch, appleTvApp];
