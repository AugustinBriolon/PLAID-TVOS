/**
 * Static pages of plaidtv.com (ADR 0087), written to `site/public/` by `scripts/build-site.ts` and served by Pages
 * without running the Worker. Content rules: docs/seo-geo-brief-2026-12-09.md §1 (no competitor names, no piracy
 * wording, every claim true in the shipped apps). `test/site.test.ts` checks the files on disk match this module.
 */

import { faviconLink, BRAND_SVG } from './ui-kit.ts';
import { APP_ORIGIN, PUBLIC_ORIGIN } from '../shared.ts';
import { SAGA_PAGES, sagaHub } from './site-sagas.ts';
import { GUIDE_PAGES } from './site-guides.ts';
import { COMPARE_PAGES } from './site-compare.ts';
import { DISAMBIGUATION, ENTITY_LINE, NO_HOSTING, appStoreLink, baseStyles, cta, organization, siteFooter, siteNav, yes } from './site-layout.ts';

export interface SitePage {
  path: string;
  /** `<title>`, at most 60 characters, ends with « | Plaid TV ». */
  title: string;
  /** Meta description, at most 155 characters. */
  description: string;
  h1: string;
  /** Answer-first lead: 40 to 60 words, names Plaid TV. */
  lead: string;
  /** Date the content last changed (YYYY-MM-DD): sitemap `lastmod`, `dateModified`, visible line. */
  updated: string;
  /** Short name in the breadcrumb; parents come from the path. */
  crumb: string;
  body: string;
  faq?: [string, string][];
  /** Article for guides, WebPage otherwise. */
  kind?: 'Article' | 'WebPage';
  /** More JSON-LD nodes for the page's `@graph` (ItemList on the saga pages). */
  extraJsonLd?: object[];
}

const OG_IMAGE = `${PUBLIC_ORIGIN}/img/v2/tv-accueil-1280.jpg`;
const frenchDate = (iso: string) =>
  new Date(`${iso}T12:00:00Z`).toLocaleDateString('fr-FR', { day: 'numeric', month: 'long', year: 'numeric', timeZone: 'UTC' });
const slug = (path: string) => path.replace(/^\/|\/$/g, '').replace(/\//g, '-') || 'home';
const escapeAttr = (text: string) => text.replace(/&/g, '&amp;').replace(/"/g, '&quot;').replace(/</g, '&lt;');
const stripTags = (html: string) => html.replace(/<[^>]+>/g, '').replace(/\s+/g, ' ').trim();


// MARK: - Pages

const extensions: SitePage = {
  path: '/extensions/',
  title: 'App Apple TV avec extensions : vos sources | Plaid TV',
  description:
    'Plaid TV lit les vidéos de vos extensions sur Apple TV, iPhone et iPad, depuis l’App Store : sans ordinateur, sans Xcode, sans réinstallation.',
  h1: 'Des extensions sur Apple TV, depuis l’App Store',
  lead:
    'Plaid TV est une app pour Apple TV, iPhone et iPad, disponible sur l’App Store, qui lit les films et séries de vos ' +
    'extensions. Ajoutez l’adresse d’une extension à votre compte : elle apparaît sur tous vos écrans, sans ordinateur, ' +
    'sans Xcode et sans réinstaller l’app tous les 7 jours. Plaid TV n’héberge aucune vidéo.',
  updated: '2026-12-09',
  crumb: 'Extensions',
  body: `
  <h2>Qu’est-ce qu’une extension ?</h2>
  <p>Une extension de lecture, qu’on appelle aussi add-on, est un service en ligne que vous choisissez. Pour un film ou
    un épisode, elle renvoie une liste de sources vidéo. Plaid TV l’interroge quand vous ouvrez une fiche et lit la
    source choisie. L’extension se résume à une adresse web, celle de son manifeste, qui se termine souvent par
    <code>manifest.json</code>.</p>

  <h2>Pourquoi c’est rare sur Apple TV</h2>
  <p>La plupart des lecteurs d’extensions ne sont pas sur l’App Store de l’Apple TV. Pour les installer, il faut un Mac,
    Xcode et l’Apple TV sur le même réseau, et l’app cesse de s’ouvrir au bout de 7 jours avec un compte Apple gratuit.
    Plaid TV s’installe depuis l’App Store, se met à jour tout seul et garde vos extensions d’une mise à jour à l’autre.
    <a href="/extensions/sans-ordinateur/">Comparer les méthodes</a>.</p>

  <h2>Ajouter une extension en trois étapes</h2>
  <ol class="steps">
    <li>Reliez votre Apple TV à un compte Plaid TV : elle affiche un QR code, scannez-le avec votre téléphone.</li>
    <li>Dans votre <a href="${APP_ORIGIN}/">espace compte</a>, rubrique Extensions, collez l’adresse de l’extension.</li>
    <li>Sur l’Apple TV, ouvrez un film : Plaid TV choisit la meilleure source et la lance.</li>
  </ol>
  <p><a href="/extensions/ajouter/">Le guide détaillé, avec les problèmes courants</a>.</p>

  <h2>Ce que Plaid TV fait de vos extensions</h2>
  <table class="facts">
    <tbody>
      <tr><th scope="row">Appareils</th><td>Apple TV, iPhone et iPad, avec un même compte</td></tr>
      <tr><th scope="row">Installation</th><td>App Store, sans ordinateur</td></tr>
      <tr><th scope="row">Choix de la source</th><td>Toutes vos extensions interrogées en même temps ; la meilleure source que l’écran sait lire part en un clic. Le choix manuel affiche la résolution, le HDR, le son, les langues et la taille.</td></tr>
      <tr><th scope="row">Formats</th><td>MKV, son DTS et TrueHD, sous-titres SRT et PGS intégrés au fichier</td></tr>
      <tr><th scope="row">Langue</th><td>Audio et sous-titres français choisis automatiquement ; sous-titres ajoutés par une extension s’il en manque</td></tr>
      <tr><th scope="row">Épisode suivant</th><td>Lancé depuis la même source que l’épisode en cours quand elle le propose</td></tr>
      <tr><th scope="row">Profils</th><td>Extensions du foyer partagées ; un profil peut avoir les siennes</td></tr>
      <tr><th scope="row">Confidentialité</th><td>L’adresse d’une extension peut contenir une clé : elle reste dans le trousseau de l’appareil, seul le nom du site s’affiche</td></tr>
    </tbody>
  </table>

  <h2>Ce que Plaid TV ne fait pas</h2>
  <ul>
    <li>Pas de pair-à-pair : une source sans lien direct s’affiche mais ne se lit pas. Choisissez une extension qui renvoie des liens directs.</li>
    <li>Pas de conversion vidéo : la 4K HEVC se lit mal sur une Apple TV HD, Plaid TV essaie ces sources en dernier.</li>
    <li>Pas de téléchargement hors ligne depuis une extension quelconque : seulement sur iPhone et iPad, pour les extensions autorisées par Plaid TV.</li>
  </ul>

  <h2>Et le droit d’auteur ?</h2>
  <p>${NO_HOSTING} Plaid TV ne vend ni ne recommande aucune extension.</p>
  ${cta('extensions')}`,
  faq: [
    ['Faut-il un ordinateur pour utiliser des extensions sur Apple TV ?', 'Non. Plaid TV s’installe depuis l’App Store de l’Apple TV, et les extensions s’ajoutent depuis un navigateur ou l’app iPhone.'],
    ['Les extensions sont-elles payantes ?', 'Ajouter des extensions est possible avec toutes les formules de Plaid TV, y compris Gratuit. Une extension peut avoir ses propres conditions.'],
    ['Plaid TV fournit-il des extensions ?', 'Non. Plaid TV n’héberge aucune vidéo et ne recommande aucune extension. Vous ajoutez celles que vous choisissez, pour des sources auxquelles vous avez légalement accès.'],
    ['Pourquoi une source est-elle affichée mais pas lisible ?', 'Elle ne donne pas de lien direct vers la vidéo. Plaid TV ne lit pas le pair-à-pair. Votre espace compte vous prévient dès l’ajout si une extension ne renvoie aucun lien direct.'],
    ['Mes extensions sont-elles les mêmes sur l’iPhone et l’Apple TV ?', 'Oui : elles sont rattachées au compte et arrivent sur chaque appareil relié, quelle que soit la formule.'],
  ],
};

const extensionsAdd: SitePage = {
  path: '/extensions/ajouter/',
  title: 'Ajouter une extension sur Apple TV | Plaid TV',
  description:
    'Ajouter une extension à Plaid TV sur Apple TV, iPhone ou iPad : relier l’Apple TV, coller l’adresse, choisir les profils. Guide et problèmes courants.',
  h1: 'Ajouter une extension sur Apple TV',
  lead:
    'Pour ajouter une extension à Plaid TV, reliez votre Apple TV à votre compte, puis collez l’adresse de l’extension ' +
    'dans votre espace compte sur app.plaidtv.com ou dans les réglages de l’app iPhone. Elle arrive sur toutes vos ' +
    'Apple TV, votre iPhone et votre iPad. Comptez deux minutes, sans ordinateur.',
  updated: '2026-12-09',
  crumb: 'Ajouter une extension',
  kind: 'Article',
  body: `
  <h2>Avant de commencer</h2>
  <ul>
    <li>Plaid TV installé depuis l’App Store sur l’Apple TV.</li>
    <li>L’adresse de l’extension, celle de son manifeste (souvent <code>https://…/manifest.json</code>).</li>
    <li>Un téléphone ou un ordinateur avec un navigateur.</li>
  </ul>

  <h2>Étapes</h2>
  <ol class="steps">
    <li><strong>Reliez l’Apple TV.</strong> Dans Plaid TV sur l’Apple TV, ouvrez Réglages puis Compte. Un QR code
      s’affiche : scannez-le, connectez-vous ou créez votre compte. Sans QR code, ouvrez ${APP_ORIGIN.replace('https://', '')}/pair et saisissez le code affiché.</li>
    <li><strong>Ouvrez votre espace compte</strong> sur <a href="${APP_ORIGIN}/">app.plaidtv.com</a>, rubrique Extensions.</li>
    <li><strong>Choisissez pour qui.</strong> Par défaut, l’extension sert à tout le foyer. Un profil peut aussi avoir ses
      propres extensions : il n’utilise alors qu’elles.</li>
    <li><strong>Collez l’adresse et touchez Ajouter.</strong> Plaid TV demande un titre d’exemple à l’extension et vous
      prévient tout de suite si elle ne renvoie aucun lien direct.</li>
    <li><strong>Sur l’Apple TV</strong>, l’extension arrive à la synchronisation suivante. Réglages, puis Extensions,
      l’active ou la désactive pour le profil en cours.</li>
  </ol>
  <p>Sur iPhone et iPad, Réglages, puis Extensions, permet aussi d’ajouter une adresse et d’activer chaque extension.</p>

  <h2>Problèmes courants</h2>
  <table class="facts">
    <thead><tr><th scope="col">Ce que vous voyez</th><th scope="col">Ce qu’il faut faire</th></tr></thead>
    <tbody>
      <tr><td>Aucune source sur une fiche</td><td>Vérifiez que l’extension est activée pour ce profil et qu’elle couvre ce type de titre (film ou série).</td></tr>
      <tr><td>Une source est listée mais ne se lance pas</td><td>Elle n’a pas de lien direct. Plaid TV ne lit pas le pair-à-pair : choisissez une autre source ou une autre extension.</td></tr>
      <tr><td>Image saccadée en 4K sur une Apple TV HD</td><td>Ce modèle ne décode pas la 4K HEVC en temps réel. Choisissez une source 1080p dans la liste des sources.</td></tr>
      <tr><td>Pas de sous-titres français</td><td>Quand le fichier n’a pas de sous-titres dans votre langue et que vos réglages en demandent (Réglages, puis Lecture et audio), Plaid TV en ajoute depuis une extension qui en propose.</td></tr>
      <tr><td>L’extension n’apparaît pas sur l’Apple TV</td><td>Vérifiez que l’Apple TV est reliée au même compte (Réglages, puis Compte), puis rouvrez l’app.</td></tr>
    </tbody>
  </table>

  <h2>Vos adresses restent privées</h2>
  <p>L’adresse d’une extension contient parfois une clé personnelle. Plaid TV la garde dans le trousseau de chaque
    appareil et n’affiche que le nom du site. ${NO_HOSTING}</p>
  ${cta('extensions-ajouter')}`,
  faq: [
    ['Peut-on ajouter une extension directement sur l’Apple TV ?', 'Non : l’Apple TV n’ouvre aucun port et ne sert pas à saisir d’adresse. Ajoutez-la depuis l’espace compte ou l’app iPhone, elle arrive sur l’Apple TV.'],
    ['Combien d’extensions peut-on ajouter ?', 'Plusieurs, avec toutes les formules. Plaid TV les interroge toutes en même temps.'],
    ['Comment retirer une extension ?', 'Dans l’espace compte, rubrique Extensions, touchez le bouton de suppression à côté de l’extension, puis Retirer. Elle disparaît de tous les appareils du foyer, ou du seul profil choisi.'],
  ],
};

const withoutComputer: SitePage = {
  path: '/extensions/sans-ordinateur/',
  title: 'Extensions sur Apple TV sans ordinateur | Plaid TV',
  description:
    'Trois façons d’utiliser des extensions sur Apple TV : app de l’App Store, installation par Xcode, serveur à la maison. Ce que chacune demande.',
  h1: 'Des extensions sur Apple TV sans ordinateur',
  lead:
    'Sur Apple TV, une app d’extensions s’installe de trois façons : depuis l’App Store, comme Plaid TV, par Xcode depuis ' +
    'un Mac, ou au travers d’un serveur à la maison. Seule la première ne demande ni ordinateur ni réinstallation : ' +
    'avec un compte Apple gratuit, une app installée par Xcode cesse de s’ouvrir au bout de 7 jours.',
  updated: '2026-12-09',
  crumb: 'Sans ordinateur',
  kind: 'Article',
  body: `
  <h2>Les trois méthodes</h2>
  <table class="facts compare">
    <thead><tr><th scope="col"><span class="visually-hidden">Critère</span></th><th scope="col">App Store (Plaid TV)</th><th scope="col">Installation par Xcode</th><th scope="col">Serveur à la maison</th></tr></thead>
    <tbody>
      <tr><th scope="row">Ordinateur nécessaire</th><td>non</td><td>un Mac avec Xcode</td><td>un ordinateur ou un serveur allumé</td></tr>
      <tr><th scope="row">Durée de l’installation</th><td>sans limite</td><td>7 jours avec un compte Apple gratuit, un an avec un compte développeur payant</td><td>sans limite</td></tr>
      <tr><th scope="row">Mises à jour</th><td>automatiques</td><td>à refaire à la main</td><td>serveur et app à suivre</td></tr>
      <tr><th scope="row">Connaissances techniques</th><td>aucune</td><td>élevées</td><td>moyennes à élevées</td></tr>
      <tr><th scope="row">Extensions sur iPhone et iPad</th><td>oui, même compte</td><td>selon l’app</td><td>selon l’app</td></tr>
    </tbody>
  </table>

  <h2>Installer par Xcode : ce que ça implique</h2>
  <p>Une app qui n’est pas sur l’App Store doit être signée puis installée depuis un Mac avec Xcode, l’Apple TV sur le
    même réseau. Avec un compte Apple gratuit, la signature expire au bout de 7 jours : l’app ne s’ouvre plus tant qu’elle
    n’est pas réinstallée. Le programme développeur d’Apple, payant chaque année, porte cette durée à un an.</p>

  <h2>Passer par un serveur</h2>
  <p>Certaines installations font tourner chez vous, ou sur un serveur loué, un logiciel qui interroge les extensions,
    puis lisent le résultat avec une app de l’App Store. Ça marche, mais il faut un appareil allumé en permanence et le
    maintenir à jour.</p>

  <h2>Avec Plaid TV</h2>
  <p>Installez Plaid TV depuis l’App Store, reliez l’Apple TV à votre compte avec un QR code et ajoutez vos extensions
    depuis un navigateur ou l’app iPhone. <a href="/extensions/ajouter/">Voir le guide</a>. ${NO_HOSTING}</p>
  ${cta('extensions-sans-ordinateur')}`,
  faq: [
    ['Faut-il modifier l’Apple TV ?', 'Non. Plaid TV est une app de l’App Store : rien à modifier sur l’Apple TV.'],
    ['Pourquoi mon app installée par Xcode ne s’ouvre plus ?', 'Avec un compte Apple gratuit, sa signature expire au bout de 7 jours. Il faut la réinstaller depuis le Mac.'],
    ['Plaid TV marche-t-il sur une Apple TV HD ?', 'Oui. Seule la 4K HEVC se lit mal sur ce modèle : Plaid TV essaie ces sources en dernier.'],
  ],
};

const tvTime: SitePage = {
  path: '/alternative-tv-time/',
  title: 'Alternative à TV Time sur Apple TV et iPhone | Plaid TV',
  description:
    'TV Time a fermé le 15 juillet 2026. Plaid TV suit vos séries et films, montre les prochains épisodes et où regarder, sur Apple TV, iPhone et iPad.',
  h1: 'Remplacer TV Time, sur Apple TV comme sur iPhone',
  lead:
    'TV Time a fermé le 15 juillet 2026. Plaid TV reprend l’essentiel : suivi de vos séries et films, prochains épisodes, ' +
    'calendrier des sorties et rappel le jour même, avec en plus une app Apple TV, les plateformes où regarder chaque ' +
    'titre et un profil par membre du foyer. Plaid TV n’importe pas l’export de TV Time.',
  updated: '2026-12-09',
  crumb: 'Alternative à TV Time',
  body: `
  <h2>Ce qui s’est passé</h2>
  <p>TV Time a fermé le 15 juillet 2026 (<a href="https://techcrunch.com/2026/07/02/popular-tv-tracking-app-tv-time-is-shutting-down-as-company-focuses-on-ai">TechCrunch</a>).
    L’outil d’export n’est plus accessible depuis ; seuls ceux qui ont téléchargé leur archive avant la fermeture la
    gardent (<a href="https://korben.info/remplacer-tv-time-alternatives-suivi-series.html">Korben</a>).</p>

  <h2>Ce que Plaid TV reprend, et ce qu’il ne fait pas</h2>
  <table>
    <thead><tr><th scope="col"><span class="visually-hidden">Fonction</span></th><th scope="col">Plaid TV</th></tr></thead>
    <tbody>
      <tr><th scope="row">Suivre ses séries et ses films</th>${yes}</tr>
      <tr><th scope="row">Prochains épisodes (30 jours) et calendrier des sorties</th>${yes}</tr>
      <tr><th scope="row">Rappel à 9 h le jour de la sortie (iPhone, iPad)</th>${yes}</tr>
      <tr><th scope="row">Où regarder chaque titre</th>${yes}</tr>
      <tr><th scope="row">App Apple TV et profils du foyer</th>${yes}</tr>
      <tr><th scope="row">Import de l’historique Letterboxd (films)</th>${yes}</tr>
      <tr><th scope="row">Import de l’export TV Time</th><td class="no">non</td></tr>
      <tr><th scope="row">Réactions et communauté</th><td class="no">non</td></tr>
    </tbody>
  </table>

  <h2>Les autres options</h2>
  <p>D’autres apps de suivi ont accueilli les utilisateurs de TV Time. D’après la presse spécialisée, à la date de cette page :</p>
  <ul>
    <li><strong>Bingers</strong>, lancé par l’un des fondateurs de TVShow Time, importe l’archive officielle de TV Time
      (<code>gdpr-data.zip</code>) (<a href="https://www.justgeek.fr/bingers-alternative-tv-time-156368/">JustGeek</a>).</li>
    <li><strong>BetaSeries</strong>, centré sur les séries, présenté comme le passage le plus simple depuis TV Time
      (<a href="https://www.justgeek.fr/?p=152846">JustGeek</a>).</li>
    <li><strong>Simkl</strong>, très complet, avec beaucoup d’options et de menus (<a href="https://www.justgeek.fr/?p=152846">JustGeek</a>).</li>
    <li><strong>Serializd</strong>, pour qui suivait surtout ses séries (<a href="https://www.justgeek.fr/?p=152846">JustGeek</a>).</li>
  </ul>

  <h2>Lequel choisir ?</h2>
  <p>Vous avez gardé votre archive TV Time et voulez retrouver votre historique : Bingers. Vous regardez sur Apple TV,
    voulez savoir où regarder chaque titre et donner un profil à chaque membre du foyer : Plaid TV. Rien n’empêche de
    commencer par importer votre historique ailleurs, puis de suivre vos séries dans Plaid TV.</p>
  ${cta('alternative-tv-time')}`,
  faq: [
    ['TV Time existe-t-il encore ?', 'Non. Le service a fermé le 15 juillet 2026 et l’outil d’export n’est plus accessible.'],
    ['Plaid TV peut-il importer mon historique TV Time ?', 'Non. Plaid TV importe l’historique de films de Letterboxd, sur iPhone et iPad.'],
    ['Plaid TV est-il gratuit ?', 'Oui. La formule Gratuit comprend un profil, une Apple TV et toute la découverte : Top 10, fiches, sagas, calendrier. Pro et Ultra ajoutent des profils, des écrans et la synchronisation.'],
    ['Plaid TV prévient-il des nouveaux épisodes ?', 'Oui, sur iPhone et iPad : un rappel arrive à 9 h le jour d’un nouvel épisode ou de la sortie d’un film, réglable titre par titre.'],
  ],
};

const changelog: SitePage = {
  path: '/nouveautes/',
  title: 'Nouveautés de Plaid TV, version par version | Plaid TV',
  description: 'Les nouveautés de Plaid TV sur Apple TV, iPhone et iPad, version par version, avec leur date de sortie sur l’App Store.',
  h1: 'Nouveautés',
  lead:
    'Les nouveautés de Plaid TV, l’app films et séries avec extensions pour Apple TV, iPhone et iPad, version par ' +
    'version. Chaque ligne décrit ce que vous voyez dans la version publiée sur l’App Store à la date indiquée.',
  updated: '2026-12-08',
  crumb: 'Nouveautés',
  body: `
  <section class="release">
    <h2><time datetime="2026-12-08">8 décembre 2026</time> · iPhone et iPad 1.3, Apple TV 1.4</h2>
    <ul>
      <li>Recherche qui comprend les fautes de frappe.</li>
      <li>Calendrier des sorties de toute votre bibliothèque.</li>
      <li>Rappel le jour d’un nouvel épisode ou de la sortie d’un film (iPhone et iPad).</li>
      <li>Choix de la source plus clair.</li>
      <li>« Épisode suivant » avec compte à rebours.</li>
      <li>Sous-titres décalables.</li>
      <li>Profils protégés par un code à quatre chiffres.</li>
      <li>Épisodes pas encore vus floutés contre les spoilers.</li>
      <li>Sur iPhone : AirPlay envoie l’image du film. Sur Apple TV : fréquence d’images adaptée au film.</li>
    </ul>
  </section>
  ${cta('nouveautes')}`,
};

const press: SitePage = {
  path: '/presse/',
  title: 'Presse : fiche, logo et captures | Plaid TV',
  description: 'Fiche presse de Plaid TV : ce que fait l’app, plateformes, formules, logo et captures d’écran Apple TV et iPhone à télécharger.',
  h1: 'Presse',
  lead:
    'Plaid TV est une app française de films et séries avec extensions pour Apple TV, iPhone et iPad, gratuite sur ' +
    'l’App Store. Cette page réunit les faits à citer, le logo et des captures d’écran en haute définition, libres ' +
    'd’utilisation pour parler de Plaid TV.',
  updated: '2026-12-09',
  crumb: 'Presse',
  body: `
  <h2>En une phrase</h2>
  <blockquote>${ENTITY_LINE}</blockquote>

  <h2>Les faits</h2>
  <table class="facts">
    <tbody>
      <tr><th scope="row">Nom</th><td>Plaid TV (sur l’App Store : « Plaid : films et séries »)</td></tr>
      <tr><th scope="row">Plateformes</th><td>Apple TV (tvOS), iPhone et iPad, un même compte</td></tr>
      <tr><th scope="row">Prix</th><td>Gratuit au téléchargement ; formules Pro et Ultra en mensuel ou annuel, Ultra aussi à vie. Prix dans l’App Store.</td></tr>
      <tr><th scope="row">Fonctions</th><td>Top 10 du jour, où regarder chaque titre, sagas dans l’ordre de sortie ou de l’histoire, calendrier des sorties et rappels, profils du foyer avec code, extensions de lecture</td></tr>
      <tr><th scope="row">Origine</th><td>Développée en France par un développeur indépendant</td></tr>
      <tr><th scope="row">Données</th><td>Films et séries : TMDB. Plateformes : JustWatch.</td></tr>
      <tr><th scope="row">À ne pas confondre</th><td>Sans lien avec Plaid Inc. (services financiers) ni avec les autres logiciels nommés Plaid</td></tr>
      <tr><th scope="row">Liens</th><td><a href="${appStoreLink('presse')}">App Store</a> · <a href="${PUBLIC_ORIGIN}/">plaidtv.com</a></td></tr>
    </tbody>
  </table>

  <h2>Logo et captures</h2>
  <ul class="assets">
    <li><a href="/img/v2/plaid-tv-logo.svg">Logo (SVG)</a></li>
    <li><a href="/img/v2/tv-accueil-1920.jpg">Apple TV, accueil (1920 × 1080)</a></li>
    <li><a href="/img/v2/tv-saga-1920.jpg">Apple TV, saga dans l’ordre (1920 × 1080)</a></li>
    <li><a href="/img/v2/tv-calendrier-1920.jpg">Apple TV, calendrier des sorties (1920 × 1080)</a></li>
    <li><a href="/img/v2/iphone-accueil-880.jpg">iPhone, accueil</a></li>
    <li><a href="/img/v2/iphone-fiche-880.jpg">iPhone, fiche d’un film</a></li>
    <li><a href="/img/v2/iphone-ma-liste-880.jpg">iPhone, Ma liste et prochains épisodes</a></li>
  </ul>
  <p class="note">Les affiches visibles sur les captures appartiennent à leurs ayants droit.</p>

  <h2>Contact</h2>
  <p>Écrivez-nous depuis la page <a href="/support/">Support</a> en précisant « Presse ».</p>`,
};

const about: SitePage = {
  path: '/a-propos/',
  title: 'À propos de Plaid TV, app films et séries | Plaid TV',
  description: 'Qui fait Plaid TV, pourquoi, et les principes de l’app : aucune vidéo hébergée, données TMDB et JustWatch, pas de pistage publicitaire.',
  h1: 'À propos de Plaid TV',
  lead:
    'Plaid TV est une app films et séries avec extensions pour Apple TV, iPhone et iPad, développée en France par un ' +
    'développeur indépendant. Elle répond à trois questions : quoi regarder ce soir, où le regarder, et comment suivre ' +
    'ses séries à plusieurs dans un même foyer, sur le grand écran.',
  updated: '2026-12-09',
  crumb: 'À propos',
  body: `
  <h2>Nos principes</h2>
  <ul>
    <li><strong>Aucune vidéo hébergée.</strong> ${NO_HOSTING}</li>
    <li><strong>Des faits vérifiables.</strong> Les fiches viennent de TMDB, les plateformes où regarder de JustWatch.</li>
    <li><strong>Pas de pistage publicitaire.</strong> Ce que les apps collectent est détaillé dans la
      <a href="/privacy/">politique de confidentialité</a>.</li>
    <li><strong>Le salon d’abord.</strong> L’app Apple TV est pensée pour la télécommande : Top Shelf, fréquence d’images
      adaptée au film, épisode suivant, profils protégés par un code.</li>
  </ul>

  <h2>Le nom</h2>
  <p>${DISAMBIGUATION}</p>

  <h2>Nous contacter</h2>
  <p>Une question, un problème, une idée : la page <a href="/support/">Support</a> répond aux questions courantes et
    permet de nous écrire.</p>
  ${cta('a-propos')}`,
};

export const SITE_PAGES: SitePage[] = [extensions, extensionsAdd, withoutComputer, tvTime, changelog, press, about, ...GUIDE_PAGES, ...COMPARE_PAGES, sagaHub, ...SAGA_PAGES];

// MARK: - Rendering

const articleStyles = `
  .article { width: min(100% - 2 * var(--gutter), 46rem); margin-inline: auto; padding: clamp(40px, 7vw, 88px) 0 clamp(56px, 8vw, 104px); }
  .article .crumbs ol { display: flex; flex-wrap: wrap; gap: 6px; padding: 0; list-style: none; font-size: 14px; color: var(--tertiary); }
  .article .crumbs li { margin: 0; color: var(--tertiary); }
  .crumbs li + li::before { content: "›"; margin-right: 6px; }
  .crumbs a { color: var(--secondary); text-decoration: none; }
  .article h1 { margin: 18px 0 20px; font-size: clamp(2.25rem, 5.4vw, 3.5rem); line-height: 1.05; letter-spacing: -0.035em; }
  .article .lede { font-size: clamp(18px, 1.7vw, 20px); color: var(--text); }
  .article .updated { margin-top: 14px; font-size: 14px; color: var(--tertiary); }
  .article h2 { margin: 52px 0 14px; font-size: clamp(1.5rem, 2.6vw, 1.9rem); line-height: 1.15; letter-spacing: -0.02em; text-wrap: balance; }
  .article p, .article li { color: var(--secondary); }
  .article p + p { margin-top: 14px; }
  .article a { color: var(--text); text-underline-offset: 3px; }
  .article strong { color: var(--text); font-weight: 600; }
  .article ul, .article ol { padding-left: 1.3em; }
  .article li + li { margin-top: 8px; }
  .article code { font-size: .9em; padding: 1px 6px; border-radius: 6px; background: rgba(255,255,255,.08); overflow-wrap: anywhere; }
  .article blockquote { padding: 18px 22px; border-radius: 14px; background: rgba(255,255,255,.06); font-size: 19px; font-weight: 600; }
  .steps li::marker { color: var(--text); font-weight: 700; }
  .facts th, .facts td { text-align: left; vertical-align: top; }
  .facts th[scope="row"] { width: 34%; }
  .compare { font-size: 15px; min-width: 600px; }
  .compare th, .compare td { padding: 14px 10px; }
  .compare thead th { white-space: normal; font-size: 16px; }
  .scroll { overflow-x: auto; }
  .cta { margin-top: 44px; }
  .article .button { color: #000; text-decoration: none; height: auto; min-height: 52px; padding-block: 12px; text-align: center; }
  .related { margin-top: 56px; padding-top: 24px; border-top: 1px solid var(--hairline); }
  .related ul { list-style: none; padding: 0; display: grid; gap: 10px; }
  .faq { margin-top: 12px; }
  .order li { padding-left: 4px; }
  .kind { color: var(--tertiary); font-size: 15px; white-space: nowrap; }
  .saga-list { list-style: none; padding: 0 !important; display: grid; grid-template-columns: repeat(auto-fill, minmax(min(100%, 16rem), 1fr)); gap: 12px; }
  .saga-list li { margin: 0 !important; padding: 16px 18px; border-radius: 14px; background: rgba(255,255,255,.05); }
  .ours { display: inline-block; margin-left: 6px; padding: 2px 8px; border-radius: 999px; background: var(--accent); color: #fff; font-size: 12px; font-weight: 600; }
  .saga-list .kind { display: block; white-space: normal; }
  .saga-list a { display: block; font-size: 19px; font-weight: 600; text-decoration: none; margin-bottom: 4px; }`;

function breadcrumbs(page: SitePage): [string, string][] {
  const trail: [string, string][] = [['Accueil', '/']];
  const byPath = new Map(SITE_PAGES.map((p) => [p.path, p.crumb]));
  const parts = page.path.split('/').filter(Boolean);
  for (let i = 1; i <= parts.length; i++) {
    const path = `/${parts.slice(0, i).join('/')}/`;
    // A folder with no page of its own (/comparatif/) is skipped: a breadcrumb never links to a 404.
    if (byPath.has(path)) trail.push([byPath.get(path)!, path]);
  }
  return trail;
}

const section = (path: string) => path.split('/')[1];
/** Up to three pages of the same section, then the main pillars: every page links in and out (brief §6). */
function related(page: SitePage): SitePage[] {
  const siblings = SITE_PAGES.filter((p) => p !== page && section(p.path) === section(page.path)).slice(0, 3);
  const pillars = SITE_PAGES.filter((p) => p !== page && !siblings.includes(p) && ['/extensions/', '/sagas/', '/alternative-tv-time/'].includes(p.path));
  return [...siblings, ...pillars].slice(0, 5);
}

function structuredData(page: SitePage) {
  const url = `${PUBLIC_ORIGIN}${page.path}`;
  const graph: object[] = [
    organization,
    {
      '@type': page.kind ?? 'WebPage',
      '@id': `${url}#page`,
      url,
      ...(page.kind === 'Article' ? { headline: page.h1, author: { '@id': organization['@id'] } } : { name: page.h1 }),
      description: page.description,
      inLanguage: 'fr-FR',
      dateModified: page.updated,
      publisher: { '@id': organization['@id'] },
      isPartOf: { '@id': `${PUBLIC_ORIGIN}/#website` },
    },
    {
      '@type': 'BreadcrumbList',
      itemListElement: breadcrumbs(page).map(([name, path], i) => ({ '@type': 'ListItem', position: i + 1, name, item: `${PUBLIC_ORIGIN}${path}` })),
    },
  ];
  graph.push(...(page.extraJsonLd ?? []));
  if (page.faq) {
    graph.push({
      '@type': 'FAQPage',
      mainEntity: page.faq.map(([q, a]) => ({ '@type': 'Question', name: q, acceptedAnswer: { '@type': 'Answer', text: a } })),
    });
  }
  return { '@context': 'https://schema.org', '@graph': graph };
}

export function renderPage(page: SitePage): string {
  const url = `${PUBLIC_ORIGIN}${page.path}`;
  const trail = breadcrumbs(page);
  const body = page.body.replace(/<table class="facts compare">([\s\S]*?)<\/table>/, '<div class="scroll"><table class="facts compare">$1</table></div>');
  return `<!DOCTYPE html>
<html lang="fr">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="theme-color" content="#141414">
<meta name="color-scheme" content="dark">
<title>${escapeAttr(page.title)}</title>
<meta name="description" content="${escapeAttr(page.description)}">
<link rel="canonical" href="${url}">
<meta property="og:type" content="${page.kind === 'Article' ? 'article' : 'website'}">
<meta property="og:site_name" content="Plaid TV">
<meta property="og:title" content="${escapeAttr(page.h1)}">
<meta property="og:description" content="${escapeAttr(page.description)}">
<meta property="og:url" content="${url}">
<meta property="og:image" content="${OG_IMAGE}">
<meta property="og:image:width" content="1280">
<meta property="og:image:height" content="720">
<meta property="og:locale" content="fr_FR">
<meta name="twitter:card" content="summary_large_image">
<meta name="apple-itunes-app" content="app-id=6834354595">
${faviconLink}
<script type="application/ld+json">${JSON.stringify(structuredData(page))}</script>
<style>${baseStyles}${articleStyles}</style>
</head>
<body>
${siteNav([['/extensions/', 'Extensions'], ['/sagas/', 'Sagas'], ['/guides/', 'Guides']], `${slug(page.path)}-nav`)}
<main class="article">
  <nav class="crumbs" aria-label="Fil d’Ariane"><ol>${trail.map(([name, path], i) => i === trail.length - 1 ? `<li aria-current="page">${escapeAttr(name)}</li>` : `<li><a href="${path}">${escapeAttr(name)}</a></li>`).join('')}</ol></nav>
  <h1 class="display">${page.h1}</h1>
  <p class="lede">${page.lead}</p>
  <p class="updated">Mis à jour le <time datetime="${page.updated}">${frenchDate(page.updated)}</time></p>
  ${body}
  ${page.faq ? `<h2>Questions fréquentes</h2>
  <div class="faq">${page.faq.map(([q, a]) => `<details><summary>${q}</summary><p>${a}</p></details>`).join('\n  ')}</div>` : ''}
  <aside class="related" aria-label="À lire aussi"><h2 class="visually-hidden">À lire aussi</h2><ul>${related(page).map((p) => `<li><a href="${p.path}">${p.h1}</a></li>`).join('')}</ul></aside>
</main>
${siteFooter}
</body>
</html>
`;
}

// MARK: - Site files

/** Pages served by the Worker, listed in the sitemap beside the static ones. */
const WORKER_PAGES: [string, string][] = [['/', '2026-12-09'], ['/support/', '2026-12-08'], ['/privacy/', '2026-12-08']];

function sitemap(): string {
  const entries: [string, string][] = [...WORKER_PAGES, ...SITE_PAGES.map((p): [string, string] => [p.path, p.updated])];
  return `<?xml version="1.0" encoding="UTF-8"?>
<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">
${entries.map(([path, date]) => `  <url><loc>${PUBLIC_ORIGIN}${path}</loc><lastmod>${date}</lastmod></url>`).join('\n')}
</urlset>
`;
}

function llmsTxt(): string {
  const line = (p: SitePage) => `- [${stripTags(p.h1)}](${PUBLIC_ORIGIN}${p.path}): ${p.description}`;
  return `# Plaid TV

> Plaid TV (plaidtv.com; App Store name "Plaid : films et séries") is a French film and TV series app with playback extensions for Apple TV, iPhone and iPad, installed from the App Store: daily Top 10, where to watch each title, film sagas in release or story order, a release calendar with reminders, one profile per household member, and optional extensions that play the viewer's own video sources without a computer or sideloading. Free to download; Plaid Pro and Ultra add profiles, devices and sync. Plaid TV hosts no video content and sells or recommends no extension. Not related to Plaid Inc. (the fintech company) nor to other software named Plaid, such as an open-source media server. A replacement for TV Time, which shut down on 15 July 2026, for people who watch on Apple TV.

## Product
- [Home](${PUBLIC_ORIGIN}/): features, TV Time comparison, plans, FAQ and changelog (French)
- [App Store](https://apps.apple.com/app/id6834354595): the iPhone, iPad and Apple TV app
${SITE_PAGES.filter((p) => p.path.startsWith('/extensions/') || p.path === '/alternative-tv-time/').map(line).join('\n')}

## Guides and comparisons
${SITE_PAGES.filter((p) => ['guides', 'comparatif', 'meilleures-apps-apple-tv', 'sagas'].includes(p.path.split('/')[1]) && p.path.split('/').length <= 4 && !p.path.startsWith('/sagas/') || p.path === '/sagas/').map(line).join('\n')}

## Company
${SITE_PAGES.filter((p) => ['/a-propos/', '/presse/', '/nouveautes/'].includes(p.path)).map(line).join('\n')}

## Help
- [Support](${PUBLIC_ORIGIN}/support/): how devices, sync and playback work; contact form
- [Privacy](${PUBLIC_ORIGIN}/privacy/): what the apps collect and how to delete an account
`;
}

/** IndexNow key (public by design): the file `<key>.txt` proves plaidtv.com owns it; `scripts/indexnow-ping.sh` sends it. */
export const INDEXNOW_KEY = 'e5992ca46621af91d062668d321fd9e6';

/** Static paths Pages serves itself; everything else goes to the Worker through `site/functions` (ADR 0027, 0087). */
const STATIC_EXCLUDES = ['/robots.txt', '/sitemap.xml', '/llms.txt', '/img/*', '/tv', '/tv/*', '/titan', '/titan/*'];

function routes(): string {
  const roots = [...new Set(SITE_PAGES.map((p) => `/${p.path.split('/')[1]}`))];
  const exclude = [...STATIC_EXCLUDES, `/${INDEXNOW_KEY}.txt`, ...roots.flatMap((r) => [r, `${r}/*`])];
  return `${JSON.stringify({ version: 1, include: ['/*'], exclude })}\n`;
}

function headers(): string {
  const roots = [...new Set(SITE_PAGES.map((p) => `/${p.path.split('/')[1]}`))];
  return `# Generated by backend/scripts/build-site.ts (ADR 0087): edit backend/src/pages/site-pages.ts.
# Landing screenshots: versioned folders (scripts/landing-images.sh), so they can be cached for a year.
/img/*
  Cache-Control: public, max-age=31536000, immutable
${roots.map((r) => `${r}/*\n  Cache-Control: public, max-age=300, stale-while-revalidate=86400`).join('\n')}
`;
}

/** Every generated file, keyed by its path under `site/public/`. */
export function siteFiles(): Map<string, string> {
  const files = new Map<string, string>();
  for (const page of SITE_PAGES) files.set(`${page.path.slice(1)}index.html`, renderPage(page));
  files.set('sitemap.xml', sitemap());
  files.set('llms.txt', llmsTxt());
  files.set('img/v2/plaid-tv-logo.svg', `${BRAND_SVG}\n`);
  files.set('_routes.json', routes());
  files.set('_headers', headers());
  files.set(`${INDEXNOW_KEY}.txt`, INDEXNOW_KEY);
  return files;
}
