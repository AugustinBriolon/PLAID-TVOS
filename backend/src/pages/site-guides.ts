/**
 * How-to guides and the page for extension authors (ADR 0088). Every step and limit is read from the shipped apps:
 * README.md (scope, playback, extensions), `AppPreferences.SubtitlePreferenceMode`, `AddonManifest`, `StreamItem`,
 * `AddonSubtitle` and `MediaService` (requests the apps send). Brief rules R1–R5 apply.
 */

import type { SitePage } from './site-pages.ts';
import { NO_HOSTING, cta } from './site-layout.ts';

const kidsProfile: SitePage = {
  path: '/guides/profil-enfant-apple-tv/',
  title: 'Profil enfant avec code sur Apple TV | Plaid TV',
  description: 'Créer un profil enfant protégé par un code à quatre chiffres dans Plaid TV sur Apple TV, iPhone et iPad : étapes, limites et formules.',
  h1: 'Un profil enfant avec code sur Apple TV',
  lead:
    'Dans Plaid TV, chaque membre du foyer a son profil, avec sa liste et sa progression. Un profil peut porter un code ' +
    'à quatre chiffres, redemandé après 10 minutes hors de l’app : le profil d’un enfant reste le sien, et les autres ' +
    'restent fermés. Le code se règle dans l’éditeur de profil, sur chaque appareil.',
  updated: '2026-12-09',
  crumb: 'Profil enfant',
  kind: 'Article',
  body: `
  <h2>Étapes</h2>
  <ol class="steps">
    <li>Sur l’Apple TV, ouvrez <strong>Profils</strong> dans la barre de gauche et créez un profil pour l’enfant.</li>
    <li>Ouvrez l’<strong>éditeur de profil</strong> du profil à protéger, celui d’un adulte par exemple, et choisissez un
      code à quatre chiffres.</li>
    <li>Plaid TV demande ce code pour ouvrir ce profil, et à nouveau après 10 minutes passées hors de l’app.</li>
  </ol>

  <h2>Ce qu’il faut savoir</h2>
  <table class="facts">
    <tbody>
      <tr><th scope="row">Où le code est gardé</th><td>Dans le trousseau de l’appareil, sous une forme chiffrée. Il n’est pas synchronisé : réglez-le sur chaque Apple TV, iPhone ou iPad.</td></tr>
      <tr><th scope="row">Ce que chaque profil garde</th><td>Sa liste, sa progression, ses suggestions ; il peut avoir ses propres extensions.</td></tr>
      <tr><th scope="row">Nombre de profils</th><td>1 avec Gratuit, 3 avec Pro, 6 avec Ultra</td></tr>
      <tr><th scope="row">Spoilers</th><td>Réglages, puis Métadonnées, « Masquer les spoilers » floute les épisodes pas encore vus.</td></tr>
    </tbody>
  </table>
  <p>Plaid TV ne filtre pas le catalogue par âge : le code protège l’accès aux profils, pas le contenu de chaque fiche.
    Pour limiter ce que l’Apple TV permet, utilisez aussi les restrictions de tvOS (Réglages de l’Apple TV, puis
    Général, Restrictions).</p>
  ${cta('guide-profil-enfant')}`,
  faq: [
    ['Le code est-il le même sur tous mes appareils ?', 'Non. Il est gardé sur chaque appareil et n’est pas synchronisé : réglez-le sur chacun.'],
    ['Que se passe-t-il si l’enfant quitte l’app ?', 'Après 10 minutes hors de Plaid TV, le code est demandé à nouveau pour un profil protégé.'],
    ['Combien de profils puis-je créer ?', 'Un avec la formule Gratuit, trois avec Pro, six avec Ultra.'],
  ],
};

const frenchSubtitles: SitePage = {
  path: '/guides/sous-titres-francais-apple-tv/',
  title: 'Sous-titres français automatiques sur Apple TV | Plaid TV',
  description: 'Plaid TV choisit l’audio et les sous-titres français sur Apple TV : réglages, taille, décalage, sous-titres ajoutés par une extension.',
  h1: 'Des sous-titres français automatiques sur Apple TV',
  lead:
    'Plaid TV choisit tout seul l’audio et les sous-titres français parmi les pistes du fichier : sous-titres forcés quand ' +
    'l’audio est en français, complets sinon. Vous réglez ce choix, la taille et un fond sombre dans Réglages, et vous ' +
    'changez de piste ou décalez les sous-titres pendant la lecture.',
  updated: '2026-12-09',
  crumb: 'Sous-titres français',
  kind: 'Article',
  body: `
  <h2>Les trois réglages d’activation</h2>
  <table class="facts">
    <tbody>
      <tr><th scope="row">Automatique</th><td>Sous-titres complets si l’audio n’est pas en français ; sous-titres forcés seulement s’il l’est.</td></tr>
      <tr><th scope="row">Toujours</th><td>Sous-titres français à chaque lecture.</td></tr>
      <tr><th scope="row">Désactivés</th><td>Aucun sous-titre au démarrage de la lecture.</td></tr>
    </tbody>
  </table>
  <p>Sur l’Apple TV : Réglages, puis Lecture &amp; audio, « Activation des sous-titres ».</p>

  <h2>Pendant la lecture</h2>
  <ul>
    <li>Glissez vers le bas sur la télécommande : les boutons Audio et Sous-titres ouvrent le choix des pistes.</li>
    <li>Le panneau des pistes décale les sous-titres de ce film par pas de 0,25 seconde.</li>
    <li>Plaid TV reprend un titre avec l’audio et les sous-titres utilisés la dernière fois par ce profil.</li>
  </ul>

  <h2>Taille et style</h2>
  <p>Réglages, puis Lecture &amp; audio, change la taille des sous-titres texte et ajoute un fond sombre, avec un aperçu.
    Vous pouvez aussi suivre le style de sous-titres défini dans les réglages d’accessibilité de l’Apple TV. Les
    sous-titres en image (PGS) gardent l’apparence du fichier.</p>

  <h2>Quand le fichier n’a pas de sous-titres français</h2>
  <p>Si vos réglages demandent des sous-titres complets et que le fichier n’en a pas en français, Plaid TV en cherche
    auprès de vos extensions qui proposent des sous-titres. <a href="/extensions/">Qu’est-ce qu’une extension ?</a>
    ${NO_HOSTING}</p>
  ${cta('guide-sous-titres')}`,
  faq: [
    ['Pourquoi n’ai-je que quelques sous-titres avec un film en français ?', 'Ce sont les sous-titres forcés, qui traduisent les passages en langue étrangère. En réglage Automatique, Plaid TV les choisit quand l’audio est en français.'],
    ['Les sous-titres sont décalés, que faire ?', 'Pendant la lecture, ouvrez le panneau Sous-titres et décalez-les par pas de 0,25 seconde. Le décalage est gardé pour ce film.'],
    ['Peut-on agrandir les sous-titres ?', 'Oui : Réglages, puis Lecture & audio, avec un aperçu. Les sous-titres en image gardent leur taille d’origine.'],
  ],
};

const mkv: SitePage = {
  path: '/guides/lire-mkv-apple-tv/',
  title: 'Lire des fichiers MKV sur Apple TV | Plaid TV',
  description: 'Plaid TV lit le MKV, le son DTS et TrueHD et les sous-titres SRT et PGS sur Apple TV, sans conversion. Formats, limites, Apple TV HD.',
  h1: 'Lire des fichiers MKV sur Apple TV',
  lead:
    'L’app vidéo d’Apple ne lit pas le MKV. Plaid TV, si : son lecteur, construit sur VLC, ouvre le MKV avec le son DTS ' +
    'ou TrueHD et les sous-titres SRT ou PGS intégrés, sans conversion. Il lit les fichiers que vos extensions ' +
    'renvoient ; il ne parcourt pas de disque réseau.',
  updated: '2026-12-09',
  crumb: 'Lire le MKV',
  kind: 'Article',
  body: `
  <h2>Formats lus</h2>
  <table class="facts">
    <tbody>
      <tr><th scope="row">Conteneurs</th><td>MKV, MP4 et les autres formats que VLC ouvre</td></tr>
      <tr><th scope="row">Son</th><td>DTS, TrueHD, et les formats courants (AAC, AC-3, E-AC-3)</td></tr>
      <tr><th scope="row">Sous-titres</th><td>SRT intégrés (texte, au style Plaid TV ou à celui de l’Apple TV) et PGS (image)</td></tr>
      <tr><th scope="row">Image</th><td>L’Apple TV passe à la fréquence d’images du film quand « Adapter au contenu » est activé</td></tr>
    </tbody>
  </table>

  <h2>Les limites</h2>
  <ul>
    <li><strong>Pas de conversion vidéo.</strong> La 4K HEVC ne se décode pas en temps réel sur une Apple TV HD : Plaid TV
      essaie ces sources en dernier sur ce modèle.</li>
    <li><strong>Une source qui échoue</strong>, ou qui ne montre pas d’image, est remplacée par la suivante, jusqu’à trois.</li>
    <li><strong>Pas de disque réseau.</strong> Plaid TV ne parcourt pas un NAS ou un partage SMB. Pour vos fichiers sur un
      NAS, une app de lecture de fichiers comme Infuse ou VLC convient mieux.</li>
  </ul>

  <h2>D’où viennent les fichiers ?</h2>
  <p>De vos extensions de lecture : Plaid TV les interroge, choisit la meilleure source que votre Apple TV sait lire et la
    lance. <a href="/extensions/">Comment fonctionnent les extensions</a>. ${NO_HOSTING}</p>
  ${cta('guide-mkv')}`,
  faq: [
    ['L’Apple TV lit-elle le MKV toute seule ?', 'Non, pas avec l’app vidéo d’Apple. Il faut une app avec son propre lecteur, comme Plaid TV.'],
    ['Plaid TV lit-il le son DTS ?', 'Oui, DTS et TrueHD, sans conversion préalable du fichier.'],
    ['Puis-je lire les films de mon NAS ?', 'Non : Plaid TV ne parcourt pas les disques réseau. Il lit les sources que renvoient vos extensions.'],
  ],
};

const forAuthors: SitePage = {
  path: '/extensions/creer/',
  title: 'Créer une extension pour Plaid TV | Plaid TV',
  description: 'Ce que Plaid TV lit d’une extension : manifeste, ressources, identifiants, flux directs, sous-titres. Spécification pour les auteurs.',
  h1: 'Créer une extension pour Plaid TV',
  lead:
    'Une extension Plaid TV est un service web qui publie un manifeste JSON et répond à des requêtes de flux et de ' +
    'sous-titres. Plaid TV l’interroge depuis l’Apple TV, l’iPhone ou l’iPad et ne lit que des liens directs HTTP ou ' +
    'HTTPS. Cette page décrit exactement ce que l’app envoie et ce qu’elle lit.',
  updated: '2026-12-09',
  crumb: 'Créer une extension',
  kind: 'Article',
  body: `
  <h2>Le manifeste</h2>
  <p>Plaid TV lit <code>{adresse}/manifest.json</code> une fois par lancement. Il y utilise :</p>
  <table class="facts">
    <tbody>
      <tr><th scope="row"><code>resources</code></th><td>Liste de noms (<code>"stream"</code>, <code>"subtitles"</code>) ou d’objets <code>{ name, types, idPrefixes }</code></td></tr>
      <tr><th scope="row"><code>types</code></th><td><code>"movie"</code>, <code>"series"</code> ; ceux d’une ressource remplacent ceux du manifeste</td></tr>
      <tr><th scope="row"><code>idPrefixes</code></th><td>Par exemple <code>["tt"]</code> ; une extension qui ne couvre pas un titre n’est pas interrogée</td></tr>
    </tbody>
  </table>
  <p>Un manifeste illisible n’empêche rien : l’extension est alors interrogée pour tous les titres.</p>

  <h2>Les flux</h2>
  <p>Requête : <code>GET {adresse}/stream/{type}/{id}.json</code>, délai de 15 secondes. <code>id</code> est l’identifiant
    IMDb du titre (<code>tt0133093</code>) ou, pour un épisode, <code>tt…:saison:épisode</code>. Réponse :
    <code>{ "streams": [ … ] }</code>. Champs lus :</p>
  <table class="facts">
    <tbody>
      <tr><th scope="row"><code>url</code></th><td>Lien direct <code>http</code> ou <code>https</code> vers la vidéo. Sans lui, la source s’affiche mais ne se lit pas.</td></tr>
      <tr><th scope="row"><code>name</code>, <code>title</code> ou <code>description</code></th><td>Libellés : Plaid TV y lit la résolution, le HDR, le son, les langues et la taille (<code>title</code> d’abord, sinon <code>description</code>)</td></tr>
      <tr><th scope="row"><code>behaviorHints.filename</code></th><td>Nom du fichier : sert à reconnaître la source à la reprise et à demander des sous-titres</td></tr>
      <tr><th scope="row"><code>behaviorHints.videoSize</code></th><td>Taille en octets, affichée et envoyée pour les sous-titres</td></tr>
      <tr><th scope="row"><code>behaviorHints.bingeGroup</code></th><td>L’épisode suivant préfère une source du même groupe</td></tr>
      <tr><th scope="row"><code>behaviorHints.proxyHeaders.request</code></th><td>En-têtes envoyés avec la vidéo et ses aperçus (Referer, User-Agent)</td></tr>
    </tbody>
  </table>

  <h2>Les sous-titres</h2>
  <p>Requête, seulement si le manifeste déclare <code>subtitles</code> :
    <code>GET {adresse}/subtitles/{type}/{id}/videoSize={octets}&amp;filename={nom}.json</code> (la partie après l’identifiant
    est omise sans ces informations), délai de 8 secondes. Réponse : <code>{ "subtitles": [ { "url", "lang" } ] }</code>,
    <code>lang</code> en code ISO 639-2 (<code>fre</code>) ou 639-1 (<code>fr</code>).</p>

  <h2>Bonnes pratiques</h2>
  <ul>
    <li>Renvoyez des liens directs : Plaid TV n’a pas de moteur pair-à-pair, et votre espace compte prévient dès l’ajout
      si une extension n’en renvoie aucun.</li>
    <li>Mettez la résolution et la langue dans <code>name</code> ou <code>description</code> : elles servent au classement.</li>
    <li>L’adresse d’une extension peut contenir une clé personnelle : Plaid TV ne l’affiche jamais, seulement le nom du site.</li>
  </ul>
  <p>${NO_HOSTING}</p>`,
};

const letterboxd: SitePage = {
  path: '/guides/importer-letterboxd/',
  title: 'Importer son historique Letterboxd | Plaid TV',
  description: 'Importer ses films vus, notes, coups de cœur et watchlist Letterboxd dans Plaid TV sur iPhone et iPad, une fois ou en suivi automatique.',
  h1: 'Importer son historique Letterboxd',
  lead:
    'Plaid TV reprend votre historique Letterboxd sur iPhone et iPad, de deux façons : une fois, avec le fichier .zip de ' +
    'l’export de votre compte (films vus, notes, coups de cœur et watchlist), ou en suivi automatique avec votre nom ' +
    'd’utilisateur public. Les films importés affinent « Pourrait vous plaire ».',
  updated: '2026-12-09',
  crumb: 'Importer Letterboxd',
  kind: 'Article',
  body: `
  <h2>Tout l’historique, une fois</h2>
  <ol class="steps">
    <li>Sur letterboxd.com, ouvrez Réglages, puis Import &amp; Export, et choisissez <strong>Export Your Data</strong>.
      Letterboxd fournit un fichier .zip.</li>
    <li>Dans Plaid TV sur iPhone ou iPad, ouvrez <strong>Réglages</strong>, puis <strong>Letterboxd</strong>.</li>
    <li>Dans « Tout l’historique, une fois », choisissez le fichier .zip. Plaid TV retrouve chaque film et reprend vos
      films vus, vos notes, vos coups de cœur et votre watchlist.</li>
  </ol>

  <h2>Suivi automatique</h2>
  <p>Dans la même page, saisissez votre nom d’utilisateur Letterboxd. Le profil doit être public ; aucun mot de passe
    n’est demandé. Les derniers films vus sont repris à chaque ouverture de l’app.</p>

  <h2>Ce que l’import change</h2>
  <ul>
    <li>Les films vus sont marqués comme vus dans le profil en cours.</li>
    <li>Vos notes et coups de cœur affinent « Pourrait vous plaire ».</li>
    <li>La watchlist peut rejoindre Ma liste.</li>
  </ul>
  ${cta('guide-letterboxd')}`,
  faq: [
    ['L’import Letterboxd marche-t-il sur Apple TV ?', 'L’import se fait sur iPhone ou iPad. Avec Pro ou Ultra, la liste et la progression se synchronisent ensuite avec l’Apple TV.'],
    ['Faut-il donner mon mot de passe Letterboxd ?', 'Non. L’import utilise le fichier d’export, et le suivi automatique un profil public.'],
    ['Plaid TV importe-t-il l’historique de TV Time ?', 'Non. Seul Letterboxd est importé.'],
  ],
};

const topShelf: SitePage = {
  path: '/guides/top-shelf-apple-tv/',
  title: 'Reprendre la lecture depuis le Top Shelf | Plaid TV',
  description: 'Afficher vos films et séries en cours et Ma liste sur l’écran d’accueil de l’Apple TV avec Plaid TV et le Top Shelf.',
  h1: 'Vos titres en cours sur l’accueil de l’Apple TV',
  lead:
    'Le Top Shelf est la bande d’images en haut de l’écran d’accueil de l’Apple TV. Quand Plaid TV est dans la rangée du ' +
    'haut, il y montre « Reprendre la lecture » et « Ma liste » du profil en cours : un clic ouvre la fiche du titre, le ' +
    'bouton Lecture le relance.',
  updated: '2026-12-09',
  crumb: 'Top Shelf',
  kind: 'Article',
  body: `
  <h2>L’activer</h2>
  <ol class="steps">
    <li>Sur l’écran d’accueil de l’Apple TV, sélectionnez l’icône de Plaid TV et maintenez le bouton central jusqu’à ce
      qu’elle bouge.</li>
    <li>Déplacez-la dans la rangée du haut, puis validez.</li>
    <li>Sélectionnez l’icône : le Top Shelf affiche vos titres en cours et Ma liste.</li>
  </ol>

  <h2>Ce qu’il montre</h2>
  <ul>
    <li><strong>Reprendre la lecture</strong> : les films et épisodes commencés par le profil en cours.</li>
    <li><strong>Ma liste</strong> : les titres que ce profil a gardés pour plus tard.</li>
    <li>Changer de profil dans Plaid TV change le Top Shelf.</li>
  </ul>
  ${cta('guide-top-shelf')}`,
  faq: [
    ['Pourquoi le Top Shelf de Plaid TV est-il vide ?', 'L’app doit être dans la rangée du haut de l’écran d’accueil, et le profil en cours doit avoir des titres en cours ou dans Ma liste.'],
    ['Le Top Shelf montre-t-il les titres de tout le foyer ?', 'Non, seulement ceux du profil en cours dans Plaid TV.'],
  ],
};

const calendar: SitePage = {
  path: '/guides/calendrier-sorties-series/',
  title: 'Calendrier des sorties de vos séries | Plaid TV',
  description: 'Voir la date des prochains épisodes de vos séries et des films attendus, et être prévenu le jour même, avec Plaid TV sur Apple TV et iPhone.',
  h1: 'Le calendrier des sorties de vos séries',
  lead:
    'Plaid TV montre la date des prochains épisodes de chaque série que vous suivez et des films attendus de votre ' +
    'liste. Ma liste s’ouvre sur les épisodes des 30 prochains jours, le calendrier couvre jusqu’à 120 titres, et sur ' +
    'iPhone et iPad un rappel arrive à 9 h le jour de la sortie.',
  updated: '2026-12-09',
  crumb: 'Calendrier des sorties',
  kind: 'Article',
  body: `
  <h2>Prochains épisodes</h2>
  <p>Ma liste s’ouvre sur « Prochains épisodes » : les épisodes des 30 prochains jours de chaque série suivie, dans
    Ma liste ou en cours de visionnage.</p>

  <h2>Le calendrier</h2>
  <p>Le bouton calendrier, à droite du titre de Ma liste, ouvre les dates de toute votre bibliothèque, passées et à
    venir : chaque film, à sa date de sortie dans votre pays, et chaque épisode de vos séries, jusqu’à 120 titres.</p>
  <ul>
    <li><strong>Sur Apple TV</strong> : une grille du mois et le détail du jour choisi.</li>
    <li><strong>Sur iPhone et iPad</strong> : les semaines défilent, avec un bouton « Aujourd’hui ».</li>
  </ul>

  <h2>Les rappels (iPhone et iPad)</h2>
  <p>La cloche, à côté du calendrier, ouvre les notifications : un rappel à 9 h le jour d’un nouvel épisode ou de la
    sortie d’un film, avec un interrupteur par titre. Rien d’autre n’est envoyé, sauf si vous activez les annonces de
    Plaid TV.</p>

  <h2>D’où viennent les dates</h2>
  <p>De TMDB. Plaid TV les garde sur l’appareil et les redemande toutes les 12 heures pour les titres qui peuvent
    encore changer.</p>
  ${cta('guide-calendrier')}`,
  faq: [
    ['Comment savoir quand sort le prochain épisode d’une série ?', 'Ajoutez la série à Ma liste dans Plaid TV : « Prochains épisodes » et le calendrier affichent la date de chaque épisode à venir.'],
    ['Plaid TV prévient-il le jour de la sortie ?', 'Oui, sur iPhone et iPad : un rappel à 9 h, réglable titre par titre.'],
    ['Le calendrier marche-t-il sur Apple TV ?', 'Oui, sous forme de grille du mois. Les rappels, eux, arrivent sur iPhone et iPad.'],
  ],
};

const guides = [calendar, kidsProfile, frenchSubtitles, mkv, letterboxd, topShelf];

const guidesHub: SitePage = {
  path: '/guides/',
  title: 'Guides Plaid TV pour Apple TV, iPhone et iPad | Plaid TV',
  description: 'Guides pas à pas de Plaid TV sur Apple TV : profil enfant avec code, sous-titres français automatiques, lecture des fichiers MKV.',
  h1: 'Guides',
  lead:
    'Les guides de Plaid TV, l’app films et séries avec extensions pour Apple TV, iPhone et iPad : chacun répond à une ' +
    'question, avec les étapes, les réglages exacts et les limites de l’app. Pour les extensions, commencez par la page ' +
    'qui explique leur fonctionnement.',
  updated: '2026-12-09',
  crumb: 'Guides',
  body: `
  <ul class="saga-list">
    ${guides.map((g) => `<li><a href="${g.path}">${g.h1}</a></li>`).join('\n    ')}
    <li><a href="/extensions/ajouter/">Ajouter une extension sur Apple TV</a></li>
    <li><a href="/extensions/sans-ordinateur/">Des extensions sur Apple TV sans ordinateur</a></li>
  </ul>
  ${cta('guides')}`,
};

export const GUIDE_PAGES: SitePage[] = [forAuthors, guidesHub, ...guides];
