/** Static legal HTML pages — same material language as the foyer portal. */

import { brandMark, faviconLink } from './ui-kit.ts';
import { APP_ORIGIN, PUBLIC_ORIGIN } from '../shared.ts';

/** Canonical and description: search engines index these pages on plaidtv.com only (sitemap, ADR 0087). */
const indexHead = (path: string, description: string) =>
  `<link rel="canonical" href="${PUBLIC_ORIGIN}${path}">\n  <meta name="description" content="${description}">`;

/** The page document; `head` adds tags such as a description or structured data. */
export const shell = (title: string, body: string, head = '') => `<!DOCTYPE html>
<html lang="fr">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
  <meta name="theme-color" content="#141414">
  <title>${title} — Plaid</title>
  ${faviconLink}
  ${head}
  <style>
    :root {
      --canvas: #141414;
      --text: #fff;
      --secondary: rgba(255,255,255,.72);
      --tertiary: rgba(255,255,255,.44);
      --border: rgba(255,255,255,.10);
      --accent: #E50914;
      --ease: cubic-bezier(0.2, 0, 0, 1);
    }
    * { box-sizing: border-box; margin: 0; padding: 0; -webkit-font-smoothing: antialiased; }
    html { overflow-x: clip; max-width: 100%; }
    body {
      min-height: 100dvh;
      background:
        radial-gradient(ellipse 80% 50% at 50% -10%, rgba(229,9,20,.12), transparent 70%),
        var(--canvas);
      color: var(--text);
      font: 400 15px/1.55 -apple-system, BlinkMacSystemFont, "SF Pro Text", "Helvetica Neue", sans-serif;
      padding: 28px max(18px, env(safe-area-inset-right)) 48px max(18px, env(safe-area-inset-left));
      overflow-x: clip;
      max-width: 100%;
    }
    .wrap { width: min(100%, 40rem); margin: 0 auto; min-width: 0; }
    .top {
      display: flex; align-items: center; justify-content: space-between; gap: 12px;
      margin-bottom: 28px;
    }
    .brand {
      font-size: 18px; font-weight: 800; letter-spacing: -0.02em; color: var(--text);
      text-decoration: none; display: inline-flex; align-items: center; gap: 10px;
    }
    .brand-mark { width: 30px; height: 30px; flex: none; border-radius: 8px; overflow: hidden; box-shadow: 0 0 0 1px var(--border); }
    .brand-mark svg { display: block; width: 100%; height: 100%; }
    .back {
      height: 36px; padding: 0 14px; border-radius: 999px;
      border: 1px solid var(--border); background: rgba(255,255,255,.08);
      color: var(--text); font: 600 12px/1 inherit; text-decoration: none;
      display: inline-flex; align-items: center;
      transition: transform 150ms ease-out, background-color 150ms ease;
    }
    .back:active { transform: scale(0.96); }
    @media (hover: hover) and (pointer: fine) {
      .back:hover { background: rgba(255,255,255,.14); }
    }
    h1 {
      font-size: clamp(1.6rem, 4vw, 2rem); font-weight: 800;
      letter-spacing: -0.025em; line-height: 1.15; margin-bottom: 8px;
    }
    .lede { color: var(--secondary); margin-bottom: 22px; }
    .card {
      background: rgba(255,255,255,.06); border: 1px solid var(--border);
      border-radius: 20px; padding: 20px 18px;
      box-shadow: 0 18px 40px -12px rgba(0,0,0,.55), inset 0 1px 0 rgba(255,255,255,.10);
    }
    .card p, .card li { color: var(--secondary); }
    .report { margin-top: 18px; display: grid; gap: 10px; }
    .report label { color: var(--secondary); font-size: 13px; }
    .report .choice { display: flex; gap: 18px; }
    .report .choice label { font-size: 15px; color: var(--text); display: inline-flex; align-items: center; gap: 6px; }
    .report .choice input { accent-color: var(--accent); }
    .report textarea, .report input[type="email"] {
      width: 100%; padding: 12px; border-radius: 12px; border: 1px solid var(--border);
      background: rgba(0,0,0,.35); color: var(--text); font: inherit; resize: vertical;
    }
    .report textarea:focus-visible, .report input:focus-visible, .report button:focus-visible { outline: 2px solid var(--text); outline-offset: 2px; }
    .report button {
      height: 44px; border: 0; border-radius: 12px; background: var(--text); color: #000;
      font: 600 15px/1 inherit; cursor: pointer; transition: transform 150ms ease-out;
    }
    .report button:active { transform: scale(0.98); }
    .report button:disabled { opacity: .5; }
    .report #report-status { min-height: 1.5em; }
    .report .cf-turnstile { min-height: 65px; }
    .card p + p, .card ul { margin-top: 12px; }
    .card ul { padding-left: 1.15rem; }
    .card li + li { margin-top: 8px; }
    .card a { color: #fff; text-underline-offset: 2px; }
    .card h2 {
      font-size: 13px; font-weight: 700; letter-spacing: 0.04em;
      text-transform: uppercase; color: var(--tertiary); margin: 18px 0 8px;
    }
    .card h2:first-child { margin-top: 0; }
    pre {
      white-space: pre-wrap; font: inherit; color: var(--secondary);
    }
    @media (prefers-reduced-motion: reduce) {
      .back { transition: none; transform: none !important; }
    }
  </style>
</head>
<body>
  <div class="wrap">
    <div class="top">
      <a class="brand" href="/">${brandMark}Plaid</a>
      <a class="back" href="${APP_ORIGIN}/">Espace compte</a>
    </div>
    ${body}
  </div>
</body>
</html>`;

const privacyPolicyText = `Politique de confidentialité — Plaid

Dernière mise à jour : 27 novembre 2026

Plaid est une application Apple TV, iPhone et iPad pour découvrir films et séries, gérer les profils du foyer et reprendre la lecture. Les extensions de lecture sont optionnelles et configurées par vous. Plaid n’héberge aucun contenu vidéo.

Données collectées si vous créez un compte
• Adresse e-mail et mot de passe (hashé) pour l’authentification
• Nom et modèle de l’appareil, et version de l’app, pour la liste des sessions
• Profils, « Ma liste », avis et progression de lecture, synchronisés entre vos appareils avec les formules Pro et Ultra
• Extensions que vous ajoutez à votre compte (leur adresse)

Données collectées pour faire fonctionner et améliorer l’app
• Mesures d’usage anonymes : première ouverture, première lecture, échec de chargement ou de lecture avec un code de cause, affichage des offres. Elles portent un identifiant tiré au hasard à l’installation, sans lien avec votre identité
• Rapports de plantage (iPhone et iPad) : type d’appareil, version du système et de l’app, emplacement de l’erreur dans le code
• Messages envoyés par « Signaler un problème » ou la page Support : votre texte, le type d’appareil, et votre e-mail si vous demandez une réponse
• « Lire sur… » : la demande envoyée à un autre écran contient le lien de la source choisie ; elle est gardée le temps d’être remise. L’écran qui la reçoit indique ensuite si la lecture a démarré ou le message d’erreur affiché, pour que l’iPhone vous le dise ; gardé une heure au plus
• Diagnostic du cast (iPhone et iPad, compte connecté) : après chaque envoi vers un Chromecast ou de l’image vers une TV AirPlay, ce qu’en ont dit le lecteur et la TV (nom de l’appareil et des autres appareils de diffusion trouvés sur votre réseau, formats du film, erreurs, moments où l’app passe en arrière-plan), avec les adresses des sources réduites à leur domaine ; gardé 30 jours. Un diagnostic qui n’a pas pu partir est gardé sur l’appareil 7 jours au plus et renvoyé au lancement suivant

Services tiers
• TMDB (catalogue, fiches, images) : l’Apple TV demande à TMDB les titres affichés ; TMDB reçoit l’adresse IP de l’appareil
• Extensions que vous configurez : elles reçoivent l’identifiant du titre demandé et l’adresse IP de l’appareil
• Letterboxd, si vous importez votre profil : l’app lit votre profil public ; Letterboxd reçoit l’adresse IP de l’appareil
• YouTube : la bande-annonce s’ouvre dans l’app YouTube, soumise aux règles de Google
• Apple : achats et abonnements ; Plaid ne reçoit aucune donnée de carte bancaire
• Stripe : abonnements souscrits sur le site ; Stripe reçoit l’adresse e-mail du compte et les données de paiement, Plaid ne reçoit aucune donnée de carte bancaire

Finalité
• Fournir le compte foyer, l’appairage et la synchronisation multi-appareils
• Repérer et corriger les pannes
• Permettre la révocation d’une session (déconnexion d’un appareil)

Conservation et sécurité
• Les données sont stockées sur Cloudflare (Worker + base D1)
• Les jetons d’accès sont liés à une session révocable
• Pas de publicité, pas de tracking publicitaire, pas de revente de données

Vos droits
• Vous pouvez supprimer des profils, vous déconnecter, ou demander la suppression du compte via le support

Suppression du compte
• Dans l’app (Réglages → Compte) : « Supprimer le compte » efface immédiatement le compte et les données cloud associées (profils, Ma liste, progression, sessions, extensions synchronisées).

Contact
• support : https://plaidtv.com/support/
• a.briolon92@gmail.com`;

export const privacyPolicyHTML = shell(
  'Confidentialité',
  `<h1>Confidentialité</h1>
   <p class="lede">Ce que Plaid collecte, pourquoi, et comment le supprimer.</p>
   <div class="card"><pre>${privacyPolicyText.replace(/</g, '&lt;')}</pre></div>`,
  indexHead('/privacy/', 'Ce que Plaid TV collecte sur Apple TV, iPhone et iPad, pourquoi, combien de temps, et comment supprimer votre compte et vos données.')
);

/** The support page; with a Turnstile site key the form proves a person before sending (ADR 0058). */
export const supportPage = (turnstileSiteKey?: string) => shell(
  'Support',
  `<h1>Support</h1>
   <p class="lede">Plaid est une app Apple TV, iPhone et iPad pour découvrir films et séries, gérer les profils du foyer et reprendre la lecture.</p>
   <div class="card">
     <h2>Compte &amp; appareils</h2>
     <p>Ouvrez <a href="${APP_ORIGIN}/">l’espace compte</a> pour jumeler une Apple TV, gérer vos extensions ou vos appareils.</p>
     <h2>Ce qu’il faut savoir</h2>
     <ul>
       <li><strong>Appareils.</strong> Gratuit : 1 appareil Apple. Pro : 3. Ultra : sans limite pour un foyer (plafond technique de 50). Au-delà, le plus ancien appareil est déconnecté et l’app vous le dit.</li>
       <li><strong>Synchronisation.</strong> Profils, liste et progression se retrouvent d’un écran à l’autre avec Pro et Ultra. En formule gratuite, ils restent sur l’appareil.</li>
       <li><strong>Lecture à plusieurs.</strong> Certains fournisseurs n’acceptent qu’un lieu à la fois. Si la lecture est refusée quand un autre écran regarde, donnez à chaque profil sa propre extension dans l’espace compte.</li>
       <li><strong>« Lire sur… ».</strong> L’Apple TV reçoit la lecture quand Plaid y est ouvert. Vers un Chromecast, l’iPhone doit rester allumé, dans Plaid, sur le même Wi-Fi.</li>
       <li><strong>Hors ligne.</strong> Les téléchargements ne sont proposés que pour les extensions qui les autorisent.</li>
       <li><strong>Bandes-annonces.</strong> Elles s’ouvrent dans l’app YouTube.</li>
     </ul>
     <h2>Confidentialité</h2>
     <p><a href="/privacy">Politique de confidentialité</a>.</p>
     <h2>Contact</h2>
     <p><a href="mailto:a.briolon92@gmail.com">a.briolon92@gmail.com</a></p>
   </div>
   <form class="card report" id="report-form">
     <h2 id="report-title">Signaler un problème ou proposer une idée</h2>
     <div class="choice" role="radiogroup" aria-labelledby="report-title">
       <label><input type="radio" name="kind" value="bug" checked> Un problème</label>
       <label><input type="radio" name="kind" value="idea"> Une idée</label>
     </div>
     <label for="report-message">Votre message</label>
     <textarea id="report-message" rows="6" maxlength="2000" required placeholder="Que s’est-il passé, sur quel appareil ? Ou : qu’aimeriez-vous voir dans Plaid ?"></textarea>
     <label for="report-contact">Votre e-mail, si vous souhaitez une réponse (facultatif)</label>
     <input id="report-contact" type="email" autocomplete="email" maxlength="254" placeholder="vous@exemple.fr">
     <input type="text" id="report-website" name="website" tabindex="-1" autocomplete="off" aria-hidden="true" style="position:absolute;left:-9999px;width:1px;height:1px;opacity:0">
     ${turnstileSiteKey ? `<div class="cf-turnstile" data-sitekey="${turnstileSiteKey.replace(/[^\w-]/g, '')}" data-theme="dark" data-language="fr" data-size="flexible"></div>` : ''}
     <button type="submit" id="report-send">Envoyer</button>
     <p id="report-status" role="status" aria-live="polite"></p>
   </form>
   <script>
   (function () {
     var form = document.getElementById('report-form');
     var status = document.getElementById('report-status');
     var wanted = new URLSearchParams(location.search).get('kind');
     if (wanted === 'idea' || wanted === 'bug') form.querySelector('input[value="' + wanted + '"]').checked = true;
     form.addEventListener('submit', function (event) {
       event.preventDefault();
       var send = document.getElementById('report-send');
       var contact = document.getElementById('report-contact').value.trim();
       send.disabled = true;
       status.textContent = 'Envoi…';
       fetch('/api/reports', {
         method: 'POST',
         headers: { 'Content-Type': 'application/json' },
         body: JSON.stringify({
           kind: form.querySelector('input[name="kind"]:checked').value,
           message: document.getElementById('report-message').value,
           platform: 'web', wantsReply: contact !== '', contact: contact, website: document.getElementById('report-website').value,
           turnstileToken: (form.querySelector('[name="cf-turnstile-response"]') || {}).value || ''
         })
       }).then(function (res) { return res.json().then(function (data) { return { ok: res.ok, data: data }; }); })
         .then(function (res) {
           status.textContent = res.ok ? 'Merci, votre message est bien arrivé.' : (res.data.error || 'Envoi impossible.');
           if (res.ok) form.reset();
           // A Turnstile token works once.
           if (window.turnstile) window.turnstile.reset();
         })
         .catch(function () { status.textContent = 'Envoi impossible. Vérifiez votre connexion.'; })
         .then(function () { send.disabled = false; });
     });
   })();
   </script>
   ${turnstileSiteKey ? '<script src="https://challenges.cloudflare.com/turnstile/v0/api.js" async defer></script>' : ''}`,
  indexHead('/support/', 'Aide de Plaid TV : relier une Apple TV, appareils et formules, synchronisation, extensions, lecture sur un autre écran, et formulaire de contact.')
);
