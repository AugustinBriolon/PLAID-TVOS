/**
 * Shared shell of the public site on plaidtv.com: the product page (`landing.ts`, rendered by the Worker) and the
 * static pages written by `scripts/build-site.ts` (ADR 0087). One set of tokens, navigation and footer, so every
 * public page reads as the same product and repeats the same entity facts (docs/seo-geo-brief-2026-12-09.md §1, R6).
 */

import { brandMark } from './ui-kit.ts';
import { APP_ORIGIN, PUBLIC_ORIGIN } from '../shared.ts';

export const APP_STORE_URL = 'https://apps.apple.com/app/id6834354595';

/**
 * App Store link tagged with the page it comes from (`ct`). shortcut: App Store Connect only reports campaigns once the
 * provider token `pt` (App Store Connect → App Analytics → Campaigns) is added here; until then `ct` is ignored.
 */
export const appStoreLink = (campaign: string) => `${APP_STORE_URL}?ct=${encodeURIComponent(campaign)}`;

/** Table cell for a yes: a check mark with text engines can read. */
export const yes = '<td class="yes"><span class="visually-hidden">oui</span></td>';
/** Download button closing a static page. */
export const cta = (campaign: string, label = 'Télécharger Plaid TV sur l’App Store') =>
  `<p class="cta"><a class="button button-large" href="${appStoreLink(campaign)}">${label}</a></p>`;

/** The entity line (brief §3, decision D1): the same words on every page, in the App Store and in social bios. */
export const ENTITY_LINE = 'Plaid TV, l’app films et séries avec extensions pour Apple TV, iPhone et iPad.';
export const DISAMBIGUATION =
  'Application films et séries avec extensions pour Apple TV, iPhone et iPad. Sans lien avec Plaid Inc. ' +
  '(services financiers) ni avec les autres logiciels nommés Plaid.';
/** Said on every page that touches extensions (brief R4). */
export const NO_HOSTING =
  'Plaid TV n’héberge ni ne fournit aucun contenu vidéo. Les extensions sont optionnelles : utilisez uniquement des ' +
  'sources auxquelles vous avez légalement accès.';

export const organization = {
  '@type': 'Organization',
  '@id': `${PUBLIC_ORIGIN}/#organization`,
  name: 'Plaid TV',
  url: `${PUBLIC_ORIGIN}/`,
  logo: `${PUBLIC_ORIGIN}/img/v2/plaid-tv-logo.svg`,
  disambiguatingDescription: DISAMBIGUATION,
  sameAs: [APP_STORE_URL],
};

export const baseStyles = `
  :root {
    --canvas: #141414; --text: #fff; --secondary: rgba(255,255,255,.72); --tertiary: rgba(255,255,255,.57);
    --hairline: rgba(255,255,255,.12); --accent: #E50914;
    --ease-out: cubic-bezier(0.23, 1, 0.32, 1);
    --gutter: clamp(20px, 5vw, 40px);
  }
  * { box-sizing: border-box; margin: 0; padding: 0; }
  html { overflow-x: clip; -webkit-font-smoothing: antialiased; -webkit-text-size-adjust: 100%; }
  body { background: var(--canvas); color: var(--text); font: 400 17px/1.55 -apple-system, BlinkMacSystemFont, "SF Pro Text", system-ui, sans-serif; overflow-x: clip; }
  a { color: inherit; }
  img { display: block; max-width: 100%; height: auto; }
  .container { width: min(100% - 2 * var(--gutter), 75rem); margin-inline: auto; }

  .display { font-family: -apple-system, BlinkMacSystemFont, "SF Pro Display", system-ui, sans-serif; font-weight: 700; text-wrap: balance; }
  .h-hero { font-size: clamp(2.75rem, 7.5vw, 5.75rem); line-height: 1.02; letter-spacing: -0.045em; }
  .h-section { font-size: clamp(2rem, 4.6vw, 3.5rem); line-height: 1.05; letter-spacing: -0.035em; }
  .h-small { font-size: clamp(1.6rem, 3vw, 2.25rem); line-height: 1.1; letter-spacing: -0.025em; }
  .eyebrow { font-size: 14px; font-weight: 600; letter-spacing: 0.01em; color: var(--tertiary); }
  .muted { color: var(--secondary); }
  .muted strong { color: var(--text); font-weight: 600; }
  .muted a { color: var(--text); text-underline-offset: 3px; }

  /* Navigation: a translucent layer the page scrolls under. */
  body > nav { position: sticky; top: 0; z-index: 10; background: rgba(20,20,20,.72); backdrop-filter: saturate(180%) blur(20px); -webkit-backdrop-filter: saturate(180%) blur(20px); }
  body > nav::after { content: ""; position: absolute; inset: auto 0 -1px; height: 1px; background: linear-gradient(90deg, transparent, var(--hairline), transparent); }
  body > nav .container { display: flex; align-items: center; justify-content: space-between; height: 56px; }
  .brand { display: inline-flex; align-items: center; gap: 10px; font-weight: 700; font-size: 17px; letter-spacing: -0.01em; text-decoration: none; }
  .brand-mark { width: 28px; height: 28px; border-radius: 7px; overflow: hidden; }
  .brand-mark svg { display: block; width: 100%; height: 100%; }
  .nav-links { display: flex; align-items: center; gap: 22px; font-size: 14px; }
  .nav-links .link { color: var(--secondary); text-decoration: none; transition: color 150ms ease; }

  .button { display: inline-flex; align-items: center; justify-content: center; border: 1px solid transparent; border-radius: 999px; background: #fff; color: #000; font-weight: 600; text-decoration: none; -webkit-tap-highlight-color: transparent; transition-property: scale, background-color; transition-duration: 150ms; transition-timing-function: ease-out; }
  .button:active { scale: 0.96; }
  .button-small { height: 32px; padding: 0 14px; font-size: 14px; }
  .button-large { height: 52px; padding: 0 28px; font-size: 17px; }
  .button-quiet { background: transparent; color: var(--text); border-color: rgba(255,255,255,.28); }
  a:focus-visible, summary:focus-visible { outline: 2px solid #fff; outline-offset: 3px; border-radius: 8px; }
  @media (hover: hover) and (pointer: fine) {
    .nav-links .link:hover { color: var(--text); }
    .button:hover { background: #e8e8e8; }
    .button-quiet:hover { background: rgba(255,255,255,.08); }
  }

  table { width: 100%; border-collapse: collapse; font-size: 16px; }
  th, td { padding: 16px 12px; text-align: center; border-bottom: 1px solid var(--hairline); }
  th:first-child, td:first-child { text-align: left; padding-left: 0; color: var(--secondary); font-weight: 400; }
  thead th { font-size: 19px; font-weight: 600; letter-spacing: -0.01em; vertical-align: bottom; white-space: nowrap; }
  thead th small { display: block; width: max-content; margin: 0 auto 8px; padding: 3px 9px; border-radius: 999px; background: var(--accent); font-size: 12px; font-weight: 600; letter-spacing: 0; }
  td.yes::before { content: "✓"; font-weight: 600; }
  td.no { color: var(--tertiary); }
  .note { margin-top: 20px; font-size: 15px; color: var(--tertiary); }

  details { border-bottom: 1px solid var(--hairline); }
  details:first-of-type { border-top: 1px solid var(--hairline); }
  summary { cursor: pointer; list-style: none; position: relative; padding: 22px 40px 22px 0; font-size: 18px; font-weight: 600; letter-spacing: -0.01em; }
  summary::-webkit-details-marker { display: none; }
  summary::after { content: ""; position: absolute; right: 6px; top: 50%; width: 9px; height: 9px; border-right: 2px solid var(--tertiary); border-bottom: 2px solid var(--tertiary); translate: 0 -70%; rotate: 45deg; transition: rotate 200ms var(--ease-out), translate 200ms var(--ease-out); }
  details[open] summary::after { rotate: 225deg; translate: 0 -20%; }
  details p { padding: 0 40px 24px 0; color: var(--secondary); }

  footer { padding: 28px 0 56px; font-size: 13px; color: var(--tertiary); border-top: 1px solid var(--hairline); }
  footer p + p { margin-top: 8px; }
  .footer-links { display: flex; flex-wrap: wrap; gap: 8px 20px; margin-bottom: 14px; list-style: none; }
  footer a { color: var(--secondary); text-decoration: none; }
  @media (hover: hover) and (pointer: fine) { footer a:hover { color: var(--text); } }

  .visually-hidden { position: absolute; width: 1px; height: 1px; overflow: hidden; clip-path: inset(50%); white-space: nowrap; }
  @media (max-width: 880px) {
    .nav-links .link { display: none; }
    th, td { padding: 14px 6px; font-size: 15px; }
  }
  @media (prefers-reduced-motion: reduce) { summary::after { transition: none; } }
  @media (prefers-reduced-transparency: reduce) { body > nav { background: var(--canvas); backdrop-filter: none; -webkit-backdrop-filter: none; } }
  @media (prefers-contrast: more) { :root { --secondary: rgba(255,255,255,.9); --tertiary: rgba(255,255,255,.8); --hairline: rgba(255,255,255,.4); } }`;

/** Top bar: `links` are the page's own anchors or pages, then the account link and the download button. */
export const siteNav = (links: [string, string][], campaign: string) => `<nav aria-label="Principal">
  <div class="container">
    <a class="brand" href="/">${brandMark}Plaid TV</a>
    <div class="nav-links">
      ${links.map(([href, label]) => `<a class="link" href="${href}">${label}</a>`).join('\n      ')}
      <a class="link" href="${APP_ORIGIN}/">Espace compte</a>
      <a class="button button-small" href="${appStoreLink(campaign)}">Télécharger</a>
    </div>
  </div>
</nav>`;

export const siteFooter = `<footer>
  <div class="container">
    <ul class="footer-links">
      <li><a href="/extensions/">Extensions</a></li><li><a href="/sagas/">Sagas dans l’ordre</a></li><li><a href="/guides/">Guides</a></li><li><a href="/meilleures-apps-apple-tv/">Meilleures apps Apple TV</a></li><li><a href="/alternative-tv-time/">Alternative à TV Time</a></li><li><a href="/nouveautes/">Nouveautés</a></li><li><a href="/a-propos/">À propos</a></li><li><a href="/presse/">Presse</a></li><li><a href="/support/">Support</a></li><li><a href="/privacy/">Confidentialité</a></li><li><a href="${APP_ORIGIN}/">Espace compte</a></li>
    </ul>
    <p>${ENTITY_LINE} ${NO_HOSTING} Sans lien avec Plaid Inc. (services financiers) ni avec les autres logiciels nommés Plaid.</p>
    <p><img src="/img/v2/tmdb.svg" alt="TMDB" width="99" height="13" style="vertical-align:middle;margin-right:6px">Données films et séries fournies par TMDB. Ce produit utilise TMDB et les API de TMDB, sans être approuvé, certifié ni autrement validé par TMDB.
      Disponibilités sur les plateformes : JustWatch. Affiches et images : leurs ayants droit.</p>
  </div>
</footer>`;
