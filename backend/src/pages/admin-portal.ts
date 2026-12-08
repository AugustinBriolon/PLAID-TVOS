/**
 * Admin console, served at `/admin`. Talks only to `/api/admin/*` (see `admin.ts`).
 * The admin token lives in sessionStorage: closing the tab ends the admin session.
 */

import { renderPage, icon, brandMark } from './ui-kit.ts';

const styles = String.raw`
.auth { min-height: 100dvh; display: grid; place-items: center; padding: 32px 16px; }
.auth-card { width: min(380px, 100%); display: grid; gap: 24px; }
.shell { min-height: 100dvh; padding-bottom: calc(72px + env(safe-area-inset-bottom)); }
.side { position: fixed; z-index: 10; left: 0; right: 0; bottom: 0; padding: 6px 8px calc(6px + env(safe-area-inset-bottom)); display: flex; background: rgb(20 20 20 / 0.86); backdrop-filter: blur(20px) saturate(160%); -webkit-backdrop-filter: blur(20px) saturate(160%); box-shadow: 0 -1px 0 var(--line); }
.side .brand, .side .side-foot { display: none; }
.tabs { display: flex; flex: 1; gap: 4px; }
.tab { position: relative; flex: 1; min-height: 52px; display: grid; justify-items: center; align-content: center; gap: 2px; border: 0; border-radius: 12px; background: none; color: var(--text-3); font-size: 11px; font-weight: 600; cursor: pointer; transition: background-color 150ms var(--ease-out), color 150ms var(--ease-out); }
.tab[aria-current="page"] { color: var(--text); background: rgb(255 255 255 / 0.08); }
.tab:focus-visible { outline: 2px solid #fff; outline-offset: 2px; }
.tab .count { position: absolute; top: 4px; left: calc(50% + 6px); min-width: 18px; height: 18px; padding: 0 5px; border-radius: 9px; background: var(--accent); color: #fff; font-size: 11px; font-weight: 700; line-height: 18px; text-align: center; font-variant-numeric: tabular-nums; }
.wrap { max-width: 1120px; margin: 0 auto; padding: 20px 16px 32px; }
.view-head { display: flex; flex-wrap: wrap; align-items: center; justify-content: space-between; gap: 12px; margin-bottom: 20px; }
.view-head .seg, .panel-head .seg { flex: 0 1 auto; max-width: 100%; }
.view-head .seg label, .panel-head .seg label { white-space: nowrap; padding-inline: 12px; }
.mobile-only { display: inline-flex; }
.kpis { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 12px; }
.kpi { background: var(--panel); border-radius: var(--r-lg); padding: 16px 18px; display: grid; gap: 2px; min-width: 0; }
.kpi-label { font-size: 13px; color: var(--text-2); }
.kpi strong { font-size: 30px; line-height: 1.15; font-weight: 700; letter-spacing: -0.02em; font-variant-numeric: tabular-nums; }
.kpi-sub { font-size: 13px; color: var(--text-3); }
.kpi[data-tone="alert"] strong { color: var(--warn); }
.panels { display: grid; gap: 12px; margin-top: 12px; }
.panel { background: var(--panel); border-radius: var(--r-lg); padding: 20px; min-width: 0; display: grid; gap: 16px; align-content: start; }
.panel-head { display: flex; flex-wrap: wrap; align-items: center; justify-content: space-between; gap: 10px; }
.panel-note { font-size: 13px; color: var(--text-3); }
.funnel { display: grid; gap: 14px; }
.step { display: grid; grid-template-columns: minmax(0, 1fr) auto; gap: 4px 12px; align-items: baseline; }
.step-name { font-size: 14px; color: var(--text-2); }
.step-value { font-size: 15px; font-weight: 600; font-variant-numeric: tabular-nums; }
.step-rate { margin-left: 8px; font-size: 13px; font-weight: 500; color: var(--text-3); }
.step-track { grid-column: 1 / -1; height: 10px; border-radius: 5px; background: rgb(255 255 255 / 0.06); overflow: hidden; }
.step-bar { height: 100%; min-width: 2px; border-radius: 5px; background: var(--text); opacity: 0.85; }
.step-bar[data-empty] { background: none; min-width: 0; }
.plans { display: flex; height: 14px; gap: 2px; border-radius: 7px; overflow: hidden; background: rgb(255 255 255 / 0.06); }
.plans span { min-width: 0; }
.plan-free { background: rgb(255 255 255 / 0.28); }
.plan-pro { background: rgb(255 255 255 / 0.6); }
.plan-ultra { background: #fff; }
.legend { display: grid; gap: 8px; font-size: 14px; }
.legend div { display: flex; align-items: center; gap: 8px; }
.legend i { width: 10px; height: 10px; border-radius: 3px; flex: none; }
.legend b { margin-left: auto; font-variant-numeric: tabular-nums; }
.facts { display: grid; gap: 8px; font-size: 14px; padding-top: 12px; box-shadow: 0 -1px 0 var(--line); }
.facts div { display: flex; justify-content: space-between; gap: 12px; color: var(--text-2); }
.facts b { color: var(--text); font-variant-numeric: tabular-nums; }
.days { position: relative; }
.days svg { display: block; width: 100%; height: 160px; overflow: visible; }
.days rect.bar { fill: var(--text); opacity: 0.85; }
.days rect.hit { fill: transparent; cursor: default; }
.days rect.hit:hover + rect.bar, .days rect.hit:focus + rect.bar { opacity: 1; fill: #fff; }
.days .base { stroke: var(--line-strong); stroke-width: 1; }
.days-axis { display: flex; justify-content: space-between; margin-top: 6px; font-size: 12px; color: var(--text-3); font-variant-numeric: tabular-nums; }
.days-tip { position: absolute; top: -6px; padding: 6px 10px; border-radius: 8px; background: var(--panel-raised); box-shadow: var(--shadow-pop); font-size: 13px; white-space: nowrap; pointer-events: none; translate: -50% -100%; }
.days-total { font-size: 13px; color: var(--text-3); }
.stack { display: grid; gap: 12px; }
@media (min-width: 640px) {
  .kpis { grid-template-columns: repeat(4, minmax(0, 1fr)); }
  .panels.two { grid-template-columns: minmax(0, 3fr) minmax(0, 2fr); }
}
@media (min-width: 960px) {
  .shell { padding: 0 0 0 232px; }
  .side { top: 0; right: auto; bottom: 0; width: 232px; padding: 24px 16px; flex-direction: column; gap: 28px; background: var(--panel); backdrop-filter: none; -webkit-backdrop-filter: none; box-shadow: 1px 0 0 var(--line); }
  .side .brand { display: inline-flex; padding: 0 8px; }
  .side .side-foot { display: grid; gap: 4px; margin-top: auto; }
  .tabs { flex: none; flex-direction: column; }
  .tab { flex: none; min-height: 44px; grid-auto-flow: column; justify-content: start; justify-items: start; gap: 12px; padding: 0 12px; font-size: 15px; font-weight: 500; }
  .tab .count { position: static; margin-left: auto; }
  .wrap { padding: 36px 40px 56px; }
  .mobile-only { display: none; }
}
@media (prefers-reduced-motion: reduce) { .tab { transition: none; } }
.search { position: relative; margin-bottom: 12px; }
.search .icon { position: absolute; left: 14px; top: 12px; color: var(--text-3); }
.search input { padding-left: 42px; }
.acc-cols { display: none; }
.acc-row { display: grid; grid-template-columns: minmax(0, 1fr) auto; gap: 4px 12px; align-items: center; padding: 14px 16px; }
.acc-row + .acc-row { box-shadow: 0 -1px 0 var(--line); }
.acc-meta { grid-column: 1 / -1; display: flex; gap: 12px; font-size: 13px; color: var(--text-3); }
@media (min-width: 760px) {
  .acc-cols, .acc-row { display: grid; grid-template-columns: minmax(0, 2.4fr) 80px 70px 80px 70px minmax(0, 1fr) 20px; gap: 12px; align-items: center; }
  .acc-cols { padding: 10px 16px; font-size: 12px; font-weight: 600; color: var(--text-3); text-transform: uppercase; letter-spacing: 0.06em; }
  .acc-meta { display: contents; }
  .acc-meta > span { font-size: 14px; color: var(--text-2); }
  .acc-meta .unit { display: none; }
}
.kv { display: grid; grid-template-columns: auto 1fr; gap: 6px 16px; font-size: 14px; }
.kv dt { color: var(--text-3); }
.kv dd { min-width: 0; overflow-wrap: anywhere; }
.section-title { display: flex; justify-content: space-between; align-items: center; margin-bottom: 10px; }
.chips { display: flex; flex-wrap: wrap; gap: 6px; }
.chip { padding: 6px 12px; border-radius: 999px; background: rgb(255 255 255 / 0.1); font-size: 14px; font-weight: 500; color: var(--text); }
.drawer { overscroll-behavior: contain; }
.drawer .sheet-body { gap: 28px; padding: 8px 20px 28px; }
.drawer .kv { gap: 12px 20px; font-size: 15px; }
.drawer .kv dt { color: var(--text-2); font-weight: 500; }
.drawer .kv dd { color: var(--text); font-weight: 500; }
.drawer .list { background: var(--panel-raised); border: 1px solid var(--line-strong); border-radius: var(--r-md); }
.drawer .list .row { padding: 12px 14px; gap: 12px; align-items: center; }
.drawer .list .row + .row { box-shadow: 0 -1px 0 var(--line-strong); }
.drawer .row-title { font-size: 15px; font-weight: 600; color: var(--text); }
.drawer .row-sub { color: var(--text-2); white-space: normal; overflow: visible; text-overflow: unset; line-height: 1.45; }
.drawer .glyph { background: rgb(255 255 255 / 0.1); color: var(--text); }
.drawer .card { background: var(--panel-raised); border: 1px solid var(--line-strong); padding: 18px; border-radius: var(--r-md); }
.drawer .quota { display: grid; gap: 14px; padding: 16px; border-radius: var(--r-md); background: var(--panel-raised); border: 1px solid var(--line-strong); }
.drawer .quota-note { font-size: 14px; line-height: 1.45; color: var(--text-2); }
.drawer .quota-note[data-tone="warn"] { color: #f0d78c; }
.drawer .kind { display: inline-flex; align-items: center; height: 22px; padding: 0 8px; margin-left: 8px; border-radius: 6px; font-size: 12px; font-weight: 600; background: rgb(255 255 255 / 0.12); color: var(--text); vertical-align: middle; }
.drawer .addon-url { display: block; margin-top: 4px; font-size: 13px; line-height: 1.4; color: var(--text-2); overflow-wrap: anywhere; font-family: ui-monospace, "SF Mono", Menlo, monospace; }
.drawer .row-actions { display: flex; gap: 2px; margin: -6px -6px -6px 0; }
.drawer .avatar { width: 40px; height: 40px; flex: none; border-radius: 50%; display: grid; place-items: center; color: #fff; }
.drawer .avatar svg { width: 56%; height: 56%; }
.drawer .addon-scope { display: flex; align-items: center; gap: 8px; }
.drawer .addon-scope .avatar { width: 22px; height: 22px; }
.drawer .addon-scope { margin: 14px 0 6px; }
.drawer .addon-add { margin-top: 12px; }
.drawer .revoked .row-title { color: var(--text-2); }
.downloads { display: grid; gap: 12px; }
.downloads .row { padding: 12px 14px; gap: 12px; align-items: center; }
.downloads .row-title { font-size: 14px; overflow-wrap: anywhere; }
.reports { display: grid; gap: 12px; }
.reports > .seg { max-width: 520px; }
.board { display: grid; gap: 12px; align-items: start; }
.lane { background: var(--panel); border-radius: var(--r-lg); padding: 12px; display: grid; gap: 10px; min-width: 0; align-content: start; outline: 2px solid transparent; outline-offset: -2px; transition: outline-color 120ms var(--ease-out), background-color 120ms var(--ease-out); }
.lane[data-over] { outline-color: var(--text); background: var(--panel-raised); }
.lane-head { display: flex; align-items: center; gap: 8px; padding: 4px 6px; font-size: 14px; font-weight: 600; }
.lane-head i { width: 8px; height: 8px; border-radius: 50%; background: var(--text-3); }
.lane[data-status="new"] .lane-head i { background: var(--warn); }
.lane[data-status="doing"] .lane-head i { background: #6aa9ff; }
.lane[data-status="done"] .lane-head i { background: var(--ok); }
.lane-count { margin-left: auto; min-width: 24px; padding: 0 8px; border-radius: 999px; background: rgb(255 255 255 / 0.08); color: var(--text-2); font-size: 12px; line-height: 22px; text-align: center; font-variant-numeric: tabular-nums; }
.lane-empty { padding: 20px 8px; text-align: center; font-size: 13px; color: var(--text-3); border: 1px dashed var(--line-strong); border-radius: var(--r-md); }
.ticket { background: var(--panel-raised); border: 1px solid var(--line); border-radius: var(--r-md); padding: 12px; display: grid; gap: 8px; cursor: grab; }
.ticket:active { cursor: grabbing; }
.ticket[data-dragging] { opacity: 0.4; }
.ticket:focus-visible { outline: 2px solid #fff; outline-offset: 2px; }
.ticket-meta { display: flex; flex-wrap: wrap; align-items: center; gap: 6px; font-size: 12px; color: var(--text-3); }
.ticket-id { font-variant-numeric: tabular-nums; }
.ticket-text { white-space: pre-wrap; overflow-wrap: anywhere; font-size: 14px; }
.ticket-frames { margin-top: 6px; font-size: 12px; color: var(--text-3); white-space: pre-wrap; overflow-wrap: anywhere; }
.ticket-origin { font-size: 12px; color: var(--text-3); }
/* Someone is waiting for an answer: one quiet line, no colour block. */
.reply { display: flex; flex-wrap: wrap; align-items: center; gap: 4px 8px; padding-top: 8px; box-shadow: 0 -1px 0 var(--line); font-size: 13px; color: var(--text-2); text-decoration: none; overflow-wrap: anywhere; }
.reply .icon { width: 16px; height: 16px; }
.reply b { color: var(--text); font-weight: 600; white-space: nowrap; }
@media (hover: hover) and (pointer: fine) { .reply:hover b { text-decoration: underline; } }
.reply:focus-visible { outline: 2px solid #fff; outline-offset: 2px; border-radius: 4px; }
.lane[data-status="done"] .ticket { opacity: 0.6; }
.ticket { cursor: pointer; }
.ticket-text { display: -webkit-box; -webkit-line-clamp: 4; -webkit-box-orient: vertical; overflow: hidden; }
.reply-state { margin-left: auto; font-size: 12px; white-space: nowrap; color: var(--warn); }
.reply-state[data-done] { color: var(--ok); }
#report-body .full-text { white-space: pre-wrap; overflow-wrap: anywhere; font-size: 15px; line-height: 1.5; }
#report-body .frames { padding: 12px; border-radius: 8px; background: rgb(0 0 0 / 0.25); font-size: 12px; white-space: pre-wrap; overflow-wrap: anywhere; color: var(--text-2); }
#report-body .answer { display: grid; gap: 12px; }
#report-body .check { display: flex; align-items: center; gap: 10px; min-height: 44px; font-weight: 500; cursor: pointer; }
#report-body .check input { width: 20px; height: 20px; accent-color: var(--ok); }
@media (min-width: 900px) { .board { grid-template-columns: repeat(3, minmax(0, 1fr)); } }
@media (prefers-reduced-motion: reduce) { .lane { transition: none; } }
.drawer .summary { display: grid; gap: 6px; }
.drawer .summary-plan { display: flex; align-items: center; gap: 10px; flex-wrap: wrap; }
.drawer .summary .badge { height: 26px; font-size: 14px; padding: 0 10px; }
.badge-free { background: rgb(255 255 255 / 0.12); color: var(--text); }
.drawer .quota-line { margin: -4px 0 10px; font-size: 14px; }
.drawer .online { color: var(--ok); font-weight: 600; }
.drawer .online::before { content: ""; display: inline-block; width: 7px; height: 7px; margin-right: 6px; border-radius: 50%; background: currentColor; vertical-align: 1px; }
.drawer details.fold { margin-top: 10px; }
.drawer details.fold > summary { cursor: pointer; color: var(--text-2); font-size: 14px; font-weight: 600; padding: 6px 0; list-style-position: inside; }
.drawer details.fold[open] > summary { margin-bottom: 8px; }
.drawer details.sensitive { display: grid; gap: 12px; }
.drawer details.sensitive > .card + .card { margin-top: 12px; }
.drawer .sources { margin: 0 0 8px; padding: 0; list-style: none; display: grid; gap: 6px; font-size: 14px; }
.drawer .sources li { display: flex; align-items: center; justify-content: space-between; gap: 12px; }
.drawer .compact { display: grid; gap: 8px; }
.drawer .footer-id { font-size: 12px; overflow-wrap: anywhere; }
@media (min-width: 640px) {
  dialog.sheet.drawer { width: min(560px, 100%); }
}
`;

const body = `
<main id="login-screen" class="auth" hidden>
  <div class="auth-card">
    <span class="brand">${brandMark}Plaid <small>Admin</small></span>
    <div><h1 class="title-xl">Administration</h1><p class="muted">Accès réservé à l’opérateur du service.</p></div>
    <form id="login-form" class="form-stack">
      <input type="text" autocomplete="username" value="admin" hidden>
      <label class="field"><span>Mot de passe administrateur</span><input id="admin-password" type="password" autocomplete="current-password" required></label>
      <p id="login-error" class="form-error" role="alert" hidden></p>
      <button id="login-submit" class="btn btn-primary btn-block" type="submit">${icon('shield')}Ouvrir la console</button>
    </form>
  </div>
</main>

<div id="console-screen" class="shell" hidden>
  <nav class="side" aria-label="Sections">
    <span class="brand">${brandMark}Plaid <small>Admin</small></span>
    <div class="tabs">
      <button class="tab" data-tab="overview">${icon('chart')}<span>Aperçu</span></button>
      <button class="tab" data-tab="accounts">${icon('users')}<span>Comptes</span></button>
      <button class="tab" data-tab="reports">${icon('inbox')}<span>Signalements</span><span class="count" id="reports-count" hidden></span></button>
      <button class="tab" data-tab="settings">${icon('gear')}<span>Réglages</span></button>
    </div>
    <div class="side-foot"><button class="btn btn-sm btn-quiet" data-logout>${icon('logout')}Quitter</button></div>
  </nav>
  <main class="wrap">
    <section data-view="overview" aria-labelledby="overview-title">
      <div class="view-head">
        <h1 class="title-xl" id="overview-title">Vue d’ensemble</h1>
        <div class="seg" id="period" role="radiogroup" aria-label="Période">
          <label><input type="radio" name="period" value="7">7 jours</label>
          <label><input type="radio" name="period" value="30" checked>30 jours</label>
          <label><input type="radio" name="period" value="90">90 jours</label>
        </div>
      </div>
      <div class="kpis" id="kpis"></div>
      <div class="panels two">
        <section class="panel" aria-labelledby="funnel-title">
          <div class="panel-head"><h2 class="title-md" id="funnel-title">Parcours</h2></div>
          <div class="funnel" id="funnel"></div>
          <p class="panel-note">Ouvertures et lectures : une fois par appareil, envoyées par les apps à partir de la prochaine version. Offres vues : chaque affichage compte.</p>
        </section>
        <section class="panel" aria-labelledby="plans-title">
          <h2 class="title-md" id="plans-title">Formules</h2>
          <div id="plans"></div>
          <div class="facts" id="facts"></div>
          <h3 class="title-md" style="margin-top:20px">Versions des apps <span class="muted">(30 j)</span></h3>
          <div class="facts" id="versions"></div>
        </section>
      </div>
      <div class="panels">
        <section class="panel" aria-labelledby="days-title">
          <div class="panel-head">
            <h2 class="title-md" id="days-title">Par jour</h2>
            <div class="seg" id="day-metric" role="radiogroup" aria-label="Mesure affichée">
              <label><input type="radio" name="day-metric" value="paywallViews" checked>Offres vues</label>
              <label><input type="radio" name="day-metric" value="newAccounts">Comptes</label>
              <label><input type="radio" name="day-metric" value="firstPlays">Lectures</label>
              <label><input type="radio" name="day-metric" value="sales">Ventes</label>
            </div>
          </div>
          <div class="days" id="days"></div>
        </section>
      </div>
    </section>

    <section data-view="accounts" aria-labelledby="accounts-title" hidden>
      <div class="view-head"><h1 class="title-xl" id="accounts-title">Comptes</h1></div>
      <label class="field search"><span class="sr-only">Rechercher</span>${icon('search')}<input id="search" type="search" placeholder="Rechercher par e-mail ou nom de foyer" autocomplete="off"></label>
      <div class="list">
        <div class="acc-cols"><span>Compte</span><span>Formule</span><span>Profils</span><span>Appareils</span><span>Ext.</span><span>Dernière activité</span><span></span></div>
        <div id="accounts"></div>
      </div>
      <p class="faint" id="list-caption" style="margin-top:12px"></p>
    </section>

    <section data-view="reports" class="reports" aria-labelledby="reports-title" hidden>
      <div class="view-head"><h1 class="title-xl" id="reports-title">Signalements</h1></div>
      <div class="seg" id="report-kinds" role="radiogroup" aria-label="Type de signalement">
        <label><input type="radio" name="report-kind" value="" checked>Tous</label>
        <label><input type="radio" name="report-kind" value="bug">Problèmes</label>
        <label><input type="radio" name="report-kind" value="idea">Idées</label>
        <label><input type="radio" name="report-kind" value="crash">Plantages</label>
        <label><input type="radio" name="report-kind" value="cast">Casts</label>
      </div>
      <p class="faint" id="report-account-filter" hidden>Signalements d’un seul compte. <button class="btn" id="report-account-clear">Tout afficher</button></p>
      <p class="faint">Glissez une carte d’une colonne à l’autre.</p>
      <div class="board" id="reports"></div>
    </section>

    <section data-view="settings" aria-labelledby="settings-title" hidden>
      <div class="view-head"><h1 class="title-xl" id="settings-title">Réglages</h1></div>
      <div class="stack">
        <section class="card downloads" aria-labelledby="downloads-title">
          <h2 class="title-md" id="downloads-title">Téléchargements autorisés sur iPhone</h2>
          <p class="muted">Seules les sources de ces extensions peuvent être enregistrées hors ligne. App Store : uniquement des contenus libres de droits ou dont vous détenez les droits.</p>
          <div class="list" id="download-prefixes"></div>
          <form class="inline-form" id="download-form"><label class="field"><span class="sr-only">Adresse de l’extension</span><input id="download-prefix" type="url" required placeholder="https://exemple.org/extension" class="mono"></label>
          <button class="btn" type="submit">${icon('plus')}Autoriser</button></form>
        </section>
        <section class="card downloads" aria-labelledby="alerts-title">
          <h2 class="title-md" id="alerts-title">Alertes</h2>
          <p class="muted">Ventes, signalements et plantages arrivent dans votre canal de discussion.</p>
          <div><button class="btn" id="test-alert">Envoyer un exemple de vente</button></div>
        </section>
        <div class="mobile-only"><button class="btn btn-quiet" data-logout>${icon('logout')}Quitter</button></div>
      </div>
    </section>
  </main>
</div>

<dialog id="report-dialog" class="sheet drawer" aria-labelledby="report-dialog-title">
  <div class="sheet-head"><h2 id="report-dialog-title" class="title-md">Signalement</h2><button class="btn btn-icon" data-close aria-label="Fermer">${icon('close')}</button></div>
  <div class="sheet-body" id="report-body"></div>
</dialog>

<dialog id="account-drawer" class="sheet drawer" aria-labelledby="drawer-title">
  <div class="sheet-head"><h2 id="drawer-title" class="title-md">Compte</h2><button class="btn btn-icon" data-close aria-label="Fermer">${icon('close')}</button></div>
  <div class="sheet-body" id="drawer-body"></div>
</dialog>
`;

const script = String.raw`
var TOKEN_KEY = 'plaid_admin_token';
var state = { token: null, detail: null, query: '', metrics: null, totals: null, reports: [], report: null };

function readToken() { try { return sessionStorage.getItem(TOKEN_KEY); } catch (_) { return null; } }
function storeToken(token) {
  state.token = token;
  try { token ? sessionStorage.setItem(TOKEN_KEY, token) : sessionStorage.removeItem(TOKEN_KEY); } catch (_) {}
}

function admin(path, options) {
  options = options || {};
  options.token = state.token;
  return api(path, options).then(function (res) {
    if (res.status === 401 || res.status === 503) { showLogin(res.data.error); }
    return res;
  });
}

function showLogin(message) {
  storeToken(null);
  closeDialog($('#account-drawer'));
  closeDialog($('#report-dialog'));
  $('#console-screen').hidden = true;
  $('#login-screen').hidden = false;
  $('#login-error').hidden = !message;
  $('#login-error').textContent = message || '';
  $('#admin-password').focus();
}
var TABS = ['overview', 'accounts', 'reports', 'settings'];
function showTab(name) {
  if (TABS.indexOf(name) < 0) name = 'overview';
  document.querySelectorAll('[data-view]').forEach(function (view) { view.hidden = view.dataset.view !== name; });
  document.querySelectorAll('[data-tab]').forEach(function (tab) {
    if (tab.dataset.tab === name) tab.setAttribute('aria-current', 'page'); else tab.removeAttribute('aria-current');
  });
  if (location.hash.slice(1) !== name) history.replaceState(null, '', '#' + name);
  window.scrollTo(0, 0);
}
document.querySelector('.tabs').addEventListener('click', function (e) {
  var tab = e.target.closest('[data-tab]');
  if (tab) showTab(tab.dataset.tab);
});
window.addEventListener('hashchange', function () { showTab(location.hash.slice(1)); });

function showConsole() {
  $('#login-screen').hidden = true;
  $('#console-screen').hidden = false;
  showTab(location.hash.slice(1));
  loadAccounts();
  loadMetrics();
  loadReports();
  loadDownloads();
}

$('#login-form').addEventListener('submit', function (e) {
  e.preventDefault();
  withBusy($('#login-submit'), function () {
    return api('/api/admin/login', { body: { password: $('#admin-password').value } }).then(function (res) {
      if (!res.ok) { $('#login-error').textContent = res.data.error || 'Connexion impossible.'; $('#login-error').hidden = false; return; }
      $('#admin-password').value = '';
      storeToken(res.data.token);
      showConsole();
    });
  });
});
document.querySelectorAll('[data-logout]').forEach(function (b) { b.addEventListener('click', function () { showLogin(); }); });

function renderDownloads(prefixes) {
  $('#download-prefixes').innerHTML = prefixes.length ? prefixes.map(function (p) {
    return '<div class="row"><span class="glyph">' + icon('link') + '</span><div class="row-main"><div class="row-title mono">' + esc(p) + '</div></div>' +
      iconButton('trash', 'Retirer cette extension', 'data-disallow="' + esc(p) + '"', true) + '</div>';
  }).join('') : '<p class="empty">Aucune extension : le bouton Télécharger est masqué partout.</p>';
}
/* ---------- Overview ---------- */
var DAY_LABELS = { paywallViews: 'offres vues', newAccounts: 'comptes créés', firstPlays: 'premières lectures', sales: 'ventes' };
function kpi(label, value, sub, tone) {
  return '<div class="kpi"' + (tone ? ' data-tone="' + tone + '"' : '') + '><span class="kpi-label">' + label + '</span><strong>' + value + '</strong><span class="kpi-sub">' + sub + '</span></div>';
}
function plural(n, one, many) { return n + ' ' + (n === 1 ? one : many); }
function shortDay(iso) { var p = iso.split('-'); return Number(p[2]) + '/' + Number(p[1]); }

function renderOverview() {
  var m = state.metrics, t = state.totals;
  if (!m || !t) return;
  var paying = t.pro + t.ultra;
  $('#kpis').innerHTML =
    kpi('Comptes', t.accounts, '+' + m.newAccounts + ' sur ' + m.days + ' jours') +
    kpi('Abonnés', paying, t.accounts ? Math.round(paying / t.accounts * 100) + ' % des comptes' : 'aucun compte') +
    kpi('Ventes', m.sales, plural(m.trials, 'essai en cours', 'essais en cours')) +
    kpi('À traiter', m.newReports, plural(m.playFailures, 'lecture en échec', 'lectures en échec'), m.newReports ? 'alert' : '');

  // Each rate names its base: only steps counted the same way are compared (an install, an account).
  var steps = [
    ['Premières ouvertures', m.firstOpens],
    ['Comptes créés', m.newAccounts, m.firstOpens, 'des ouvertures'],
    ['Premières lectures', m.firstPlays, m.firstOpens, 'des ouvertures'],
    ['Offres vues', m.paywallViews],
    ['Essais gratuits', m.trials, m.newAccounts, 'des comptes créés'],
    ['Ventes', m.sales, m.newAccounts, 'des comptes créés']];
  var top = Math.max.apply(null, steps.map(function (s) { return s[1]; }));
  $('#funnel').innerHTML = steps.map(function (step) {
    // Above 100 % the base is incomplete (installs from before the count started): no rate rather than a wrong one.
    var rate = step[2] && step[1] <= step[2] ? '<span class="step-rate">' + Math.round(step[1] / step[2] * 100) + ' % ' + step[3] + '</span>' : '';
    var bar = step[1] ? '<div class="step-bar" style="width:' + (step[1] / top * 100) + '%"></div>' : '<div class="step-bar" data-empty></div>';
    return '<div class="step"><span class="step-name">' + step[0] + '</span><span class="step-value">' + step[1] + rate + '</span><div class="step-track">' + bar + '</div></div>';
  }).join('');

  var plans = [['Free', t.free, 'plan-free'], ['Pro', t.pro, 'plan-pro'], ['Ultra', t.ultra, 'plan-ultra']];
  $('#plans').innerHTML = (t.accounts ? '<div class="plans" role="img" aria-label="Répartition des formules">' + plans.map(function (p) {
    return p[1] ? '<span class="' + p[2] + '" style="flex:' + p[1] + '"></span>' : '';
  }).join('') + '</div>' : '') + '<div class="legend" style="margin-top:14px">' + plans.map(function (p) {
    return '<div><i class="' + p[2] + '"></i>' + p[0] + '<b>' + p[1] + '</b></div>';
  }).join('') + '</div>';
  var pct = function (v) { return v == null ? '—' : v + ' %'; };
  $('#facts').innerHTML = '<div>Appareils connectés<b>' + t.devices + '</b></div>' +
    '<div>Part de Pro dans les ventes<b>' + pct(m.proSharePercent) + '</b></div>' +
    '<div>Paiements web lancés<b>' + m.checkoutsStarted + '</b></div>' +
    '<div>Bloqués par une limite<b>' + m.limitKicks + '</b></div>' +
    '<div>Achats de test<b>' + m.testSales + '</b></div>' +
    '<div>Lectures en échec<b>' + ((m.playFailureCodes || []).length ? m.playFailureCodes.map(function (f) { return esc(f.code) + ' ×' + f.count; }).join(', ') : '0') + '</b></div>' +
    '<div>Accueils en échec<b>' + (m.homeFailures.length ? m.homeFailures.map(function (f) { return esc(f.code) + ' ×' + f.count; }).join(', ') : '0') + '</b></div>';
  $('#versions').innerHTML = (state.versions || []).length ? state.versions.map(function (v) {
    return '<div>' + esc(versionLabel(v)) + '<b>' + v.count + '</b></div>';
  }).join('') : '<div>Aucun appareil actif</div>';
  renderDays();
}

// Builds from before the X-App-Version header send nothing; those still on the old host predate plaidtv.com (ADR 0078).
function versionLabel(v) {
  if (v.version) return v.version + (v.legacyHost ? ' · ancien domaine' : '');
  return v.legacyHost ? 'Ancienne version (ancien domaine)' : 'Ancienne version';
}

function renderDays() {
  var m = state.metrics;
  if (!m) return;
  var key = document.querySelector('input[name="day-metric"]:checked').value;
  var days = m.daily, values = days.map(function (d) { return d[key]; });
  var top = Math.max.apply(null, values), total = values.reduce(function (a, b) { return a + b; }, 0);
  if (!total) { $('#days').innerHTML = '<p class="empty">Aucune donnée sur ' + m.days + ' jours pour « ' + DAY_LABELS[key] + ' ».</p>'; return; }
  var W = 600, H = 160, slot = W / days.length, gap = Math.min(2, slot * 0.2);
  var bars = days.map(function (d, i) {
    var h = d[key] ? Math.max(3, d[key] / top * (H - 8)) : 0, x = i * slot;
    return '<rect class="hit" tabindex="0" x="' + x + '" y="0" width="' + slot + '" height="' + H + '" data-i="' + i + '" aria-label="' + shortDay(d.day) + ' : ' + d[key] + ' ' + DAY_LABELS[key] + '"></rect>' +
      '<rect class="bar" x="' + (x + gap / 2) + '" y="' + (H - h) + '" width="' + Math.max(1, slot - gap) + '" height="' + h + '" rx="' + Math.min(3, (slot - gap) / 2) + '"></rect>';
  }).join('');
  $('#days').innerHTML = '<div class="days-total">' + total + ' ' + DAY_LABELS[key] + ' · maximum ' + top + ' en un jour</div>' +
    '<svg viewBox="0 0 ' + W + ' ' + H + '" preserveAspectRatio="none" role="group" aria-label="' + DAY_LABELS[key] + ' par jour">' + bars +
    '<line class="base" x1="0" y1="' + H + '" x2="' + W + '" y2="' + H + '"></line></svg>' +
    '<div class="days-axis"><span>' + shortDay(days[0].day) + '</span><span>' + shortDay(days[Math.floor(days.length / 2)].day) + '</span><span>' + shortDay(days[days.length - 1].day) + '</span></div>' +
    '<div class="days-tip" hidden></div>';
}
function showDayTip(e) {
  var hit = e.target.closest ? e.target.closest('rect.hit') : null, tip = document.querySelector('.days-tip');
  if (!tip) return;
  if (!hit) { tip.hidden = true; return; }
  var box = hit.getBoundingClientRect(), host = $('#days').getBoundingClientRect();
  tip.textContent = hit.getAttribute('aria-label');
  tip.hidden = false;
  var half = tip.offsetWidth / 2;
  tip.style.left = Math.min(host.width - half, Math.max(half, box.left + box.width / 2 - host.left)) + 'px';
  tip.style.top = (document.querySelector('.days svg').getBoundingClientRect().top - host.top) + 'px';
}
['mouseover', 'focusin', 'click'].forEach(function (type) { $('#days').addEventListener(type, showDayTip); });
$('#days').addEventListener('mouseleave', function () { var tip = document.querySelector('.days-tip'); if (tip) tip.hidden = true; });
$('#day-metric').addEventListener('change', renderDays);
$('#period').addEventListener('change', function () { loadMetrics(); });

function loadMetrics() {
  var days = document.querySelector('input[name="period"]:checked').value;
  return admin('/api/admin/metrics?days=' + days).then(function (res) {
    if (!res.ok) return;
    state.metrics = res.data;
    var count = $('#reports-count');
    count.hidden = !res.data.newReports;
    count.textContent = res.data.newReports;
    renderOverview();
  });
}
var REPORT_KINDS = { bug: 'Problème', idea: 'Idée', crash: 'Plantage', cast: 'Cast' };
// A crash's call stack, or a cast's libVLC log (ADR 0060): same monospaced block, its own title.
function reportLog(d) {
  if (d.frames && d.frames.length) return { title: 'Pile d’appels', text: d.frames.join('\n') };
  if (d.lines && d.lines.length) return { title: 'Diagnostic du cast', text: d.lines.join('\n') };
  return null;
}
var REPORT_STATUSES = { new: 'À traiter', doing: 'En cours', done: 'Résolu' };
function ticket(r) {
  var d = r.detail || {};
  var origin = [d.platform, d.appVersion, d.device, d.os].filter(Boolean).join(' · ');
  return '<article class="ticket" draggable="true" tabindex="0" data-id="' + r.id + '" data-status="' + r.status + '" aria-label="Signalement ' + r.id + ', ' + REPORT_STATUSES[r.status] + '. Entrée pour ouvrir, flèches gauche et droite pour changer de colonne.">' +
    '<div class="ticket-meta"><span class="badge">' + REPORT_KINDS[r.kind] + '</span><span class="ticket-id">#' + r.id + '</span><span>' + esc(relativeTime(r.atMs)) + '</span></div>' +
    '<div class="ticket-text">' + esc(r.message) + '</div>' +
    (reportLog(d) ? '<details><summary class="faint">' + reportLog(d).title + '</summary><div class="ticket-frames mono">' + esc(reportLog(d).text) + '</div></details>' : '') +
    (origin ? '<div class="ticket-origin">' + esc(origin) + '</div>' : '') +
    (r.replyTo ? '<a class="reply" draggable="false" href="' + replyLink(r) + '">' + icon('reply') +
      '<b>Répondre</b><span>' + esc(r.replyTo) + '</span>' +
      '<span class="reply-state"' + (r.replied ? ' data-done>Répondu' : '>En attente') + '</span></a>' : '') +
    '</article>';
}
function replyLink(r) {
  var subject = encodeURIComponent('Plaid : votre ' + (r.kind === 'idea' ? 'idée' : 'signalement'));
  var quote = encodeURIComponent('\n\n> ' + r.message.split('\n').join('\n> '));
  return 'mailto:' + esc(r.replyTo) + '?subject=' + subject + '&body=' + quote;
}
function renderReport(r) {
  var d = r.detail || {};
  var facts = [['Type', REPORT_KINDS[r.kind]], ['Reçu', absoluteTime(r.atMs) + ' (' + relativeTime(r.atMs) + ')'], ['Plateforme', d.platform],
    ['Version de l’app', d.appVersion], ['Appareil', d.device], ['Système', d.os]].filter(function (f) { return f[1]; });
  $('#report-dialog-title').textContent = REPORT_KINDS[r.kind] + ' #' + r.id;
  $('#report-body').innerHTML =
    '<div class="seg" id="report-status" role="radiogroup" aria-label="Statut">' + Object.keys(REPORT_STATUSES).map(function (key) {
      return '<label><input type="radio" name="report-status" value="' + key + '"' + (key === r.status ? ' checked' : '') + '>' + REPORT_STATUSES[key] + '</label>';
    }).join('') + '</div>' +
    '<p class="full-text">' + esc(r.message) + '</p>' +
    (r.replyTo ? '<div class="card answer"><h3 class="title-md">Réponse attendue</h3>' +
      '<p class="muted">' + esc(r.replyTo) + '</p>' +
      '<div><a class="btn" href="' + replyLink(r) + '">' + icon('reply') + 'Répondre par e-mail</a></div>' +
      '<label class="check"><input type="checkbox" id="report-replied"' + (r.replied ? ' checked' : '') + '>Réponse envoyée</label>' +
      '<p class="faint">À cocher une fois votre e-mail parti : la carte ne peut pas passer en Résolu avant.</p></div>' : '') +
    '<dl class="kv">' + facts.map(function (f) { return '<dt>' + f[0] + '</dt><dd>' + esc(f[1]) + '</dd>'; }).join('') + '</dl>' +
    (reportLog(d) ? '<div><h3 class="title-md" style="margin-bottom:8px">' + reportLog(d).title + '</h3><div class="frames mono">' + esc(reportLog(d).text) + '</div></div>' : '') +
    (r.accountId ? '<div><button class="btn" id="report-account">' + icon('user') + 'Voir le compte</button> <button class="btn" id="report-account-only">Ses signalements</button></div>' : '<p class="faint">Envoyé sans compte connecté.</p>');
}
function openReport(id) {
  var report = (state.reports || []).filter(function (r) { return String(r.id) === String(id); })[0];
  if (!report) return;
  state.report = report;
  renderReport(report);
  var dialog = $('#report-dialog');
  if (!dialog.open) dialog.showModal();
}
$('#report-body').addEventListener('change', function (e) {
  var r = state.report;
  if (!r) return;
  if (e.target.id === 'report-replied') {
    admin('/api/admin/report/replied', { body: { id: r.id, replied: e.target.checked } }).then(function (res) {
      if (!res.ok) toast(res.data.error || 'Action impossible.', 'error');
      loadReports();
    });
  }
  if (e.target.name === 'report-status') moveReport(r.id, e.target.value);
});
$('#report-body').addEventListener('click', function (e) {
  if (e.target.closest('#report-account-only') && state.report) {
    state.reportAccount = state.report.accountId;
    closeDialog($('#report-dialog'));
    return loadReports();
  }
  if (!e.target.closest('#report-account') || !state.report) return;
  closeDialog($('#report-dialog'));
  openAccount(state.report.accountId);
});

function renderBoard(reports) {
  state.reports = reports;
  // An open ticket follows what the server now says (a refused move, a status changed from the board).
  if (state.report && $('#report-dialog').open) {
    var fresh = reports.filter(function (r) { return r.id === state.report.id; })[0];
    if (fresh) { state.report = fresh; renderReport(fresh); }
  }
  $('#reports').innerHTML = Object.keys(REPORT_STATUSES).map(function (status) {
    var cards = reports.filter(function (r) { return r.status === status; });
    // Whoever waits for an answer comes first.
    cards.sort(function (a, b) { return (b.replyTo ? 1 : 0) - (a.replyTo ? 1 : 0) || b.atMs - a.atMs; });
    return '<section class="lane" data-status="' + status + '" aria-label="' + REPORT_STATUSES[status] + '">' +
      '<div class="lane-head"><i></i>' + REPORT_STATUSES[status] + '<span class="lane-count">' + cards.length + '</span></div>' +
      (cards.length ? cards.map(ticket).join('') : '<div class="lane-empty">Rien ici</div>') + '</section>';
  }).join('');
}
function loadReports() {
  var kind = document.querySelector('input[name="report-kind"]:checked').value;
  $('#report-account-filter').hidden = !state.reportAccount;
  return admin('/api/admin/reports?kind=' + kind + (state.reportAccount ? '&account=' + encodeURIComponent(state.reportAccount) : '')).then(function (res) {
    if (res.ok) renderBoard(res.data.reports);
  });
}
function moveReport(id, status) {
  return admin('/api/admin/report/status', { body: { id: Number(id), status: status } }).then(function (res) {
    if (!res.ok) { toast(res.data.error || 'Action impossible.', 'error'); }
    loadReports();
    loadMetrics();
  });
}
$('#report-kinds').addEventListener('change', loadReports);
$('#report-account-clear').addEventListener('click', function () { state.reportAccount = null; loadReports(); });
$('#reports').addEventListener('click', function (e) {
  var card = e.target.closest('.ticket');
  // The reply link and the call-stack toggle keep their own click.
  if (card && !e.target.closest('a, summary, details')) openReport(card.dataset.id);
});
// Without a mouse: Enter opens a focused card, the left and right arrows move it.
$('#reports').addEventListener('keydown', function (e) {
  var card = e.target.closest('.ticket'), order = Object.keys(REPORT_STATUSES);
  if (card && e.target === card && e.key === 'Enter') { e.preventDefault(); openReport(card.dataset.id); return; }
  if (!card || e.target !== card || (e.key !== 'ArrowLeft' && e.key !== 'ArrowRight')) return;
  var next = order[order.indexOf(card.dataset.status) + (e.key === 'ArrowRight' ? 1 : -1)];
  if (!next) return;
  e.preventDefault();
  moveReport(card.dataset.id, next);
});
var dragged = null;
$('#reports').addEventListener('dragstart', function (e) {
  var card = e.target.closest ? e.target.closest('.ticket') : null;
  if (!card) return;
  dragged = card;
  card.setAttribute('data-dragging', '');
  e.dataTransfer.effectAllowed = 'move';
  e.dataTransfer.setData('text/plain', card.dataset.id);
});
$('#reports').addEventListener('dragend', function () {
  if (dragged) dragged.removeAttribute('data-dragging');
  dragged = null;
  document.querySelectorAll('.lane[data-over]').forEach(function (lane) { lane.removeAttribute('data-over'); });
});
$('#reports').addEventListener('dragover', function (e) {
  var lane = e.target.closest('.lane');
  if (!lane || !dragged) return;
  e.preventDefault();
  document.querySelectorAll('.lane[data-over]').forEach(function (other) { if (other !== lane) other.removeAttribute('data-over'); });
  lane.setAttribute('data-over', '');
});
$('#reports').addEventListener('drop', function (e) {
  var lane = e.target.closest('.lane');
  if (!lane || !dragged) return;
  e.preventDefault();
  if (lane.dataset.status !== dragged.dataset.status) moveReport(dragged.dataset.id, lane.dataset.status);
});
function loadDownloads() {
  return admin('/api/admin/downloads').then(function (res) { if (res.ok) renderDownloads(res.data.prefixes); });
}
$('#download-form').addEventListener('submit', function (e) {
  e.preventDefault();
  var input = $('#download-prefix');
  withBusy(e.submitter, function () {
    return admin('/api/admin/downloads/add', { body: { prefix: input.value } }).then(function (res) {
      if (!res.ok) { toast(res.data.error || 'Ajout impossible.', 'error'); return; }
      input.value = '';
      renderDownloads(res.data.prefixes);
      toast('Extension autorisée', 'success');
    });
  });
});
$('#download-prefixes').addEventListener('click', function (e) {
  var button = e.target.closest('[data-disallow]');
  if (!button) return;
  confirmAction({ title: 'Retirer cette extension ?', body: button.dataset.disallow + ' : ses sources ne pourront plus être téléchargées. Les fichiers déjà enregistrés restent lisibles.', confirmLabel: 'Retirer', danger: true }).then(function (ok) {
    if (!ok) return;
    return admin('/api/admin/downloads/remove', { body: { prefix: button.dataset.disallow } }).then(function (res) {
      if (!res.ok) { toast(res.data.error || 'Action impossible.', 'error'); return; }
      renderDownloads(res.data.prefixes);
    });
  });
});
$('#test-alert').addEventListener('click', function (e) {
  withBusy(e.currentTarget, function () {
    return admin('/api/admin/alert/test', { body: {} }).then(function (res) {
      toast(res.ok ? 'Exemple envoyé dans le canal' : (res.data.error || 'Envoi impossible.'), res.ok ? 'success' : 'error');
    });
  });
});

/* ---------- List ---------- */
function loadAccounts() {
  return admin('/api/admin/accounts?q=' + encodeURIComponent(state.query)).then(function (res) {
    if (!res.ok) return;
    var t = res.data.totals;
    if (!state.query) { state.totals = t; state.versions = res.data.versions || []; renderOverview(); }
    var accounts = res.data.accounts;
    $('#accounts').innerHTML = accounts.length ? accounts.map(function (a) {
      return '<button class="row-button acc-row" data-account="' + esc(a.id) + '">' +
        '<span class="row-main"><span class="row-title" style="display:block">' + esc(a.email) + '</span><span class="row-sub" style="display:block">' + esc(a.nickname || 'Sans nom de foyer') + '</span></span>' +
        '<span>' + planBadge(a.plan) + '</span>' +
        '<span class="acc-meta"><span class="num">' + a.profiles + '<span class="unit"> profil(s)</span></span><span class="num">' + a.devices + '<span class="unit"> appareil(s)</span></span><span class="num">' + a.addons + '<span class="unit"> ext.</span></span><span>' + relativeTime(a.lastSeenAtMs) + '</span></span>' +
        '<span class="faint" aria-hidden="true">' + icon('chevron') + '</span></button>';
    }).join('') : '<p class="empty">' + (state.query ? 'Aucun compte ne correspond.' : 'Aucun compte pour le moment.') + '</p>';
    $('#list-caption').textContent = accounts.length >= 200 ? 'Les 200 comptes les plus récents sont affichés. Affinez la recherche.' : '';
  });
}

var searchTimer = null;
$('#search').addEventListener('input', function (e) {
  clearTimeout(searchTimer);
  searchTimer = setTimeout(function () { state.query = e.target.value.trim(); loadAccounts(); }, 200);
});
$('#accounts').addEventListener('click', function (e) {
  var row = e.target.closest('[data-account]');
  if (row) openAccount(row.dataset.account);
});

/* ---------- Detail ---------- */
function openAccount(id) {
  return admin('/api/admin/account?id=' + encodeURIComponent(id)).then(function (res) {
    if (!res.ok) { toast(res.data.error || 'Compte introuvable.', 'error'); return; }
    state.detail = res.data;
    renderDetail();
    var drawer = $('#account-drawer');
    if (!drawer.open) drawer.showModal();
  });
}

function dateInputValue(ms) { return ms ? new Date(ms).toISOString().slice(0, 10) : ''; }
function absoluteTime(ms) {
  if (!ms) return '—';
  try { return new Date(ms).toLocaleString('fr-FR', { dateStyle: 'short', timeStyle: 'short' }); }
  catch (_) { return '—'; }
}
var DEVICE_TYPES = {
  appletv: { label: 'App Apple TV', glyph: 'tv' },
  iphone: { label: 'App iPhone', glyph: 'phone' },
  ipad: { label: 'App iPad', glyph: 'tablet' },
  'phone-browser': { label: 'Navigateur sur téléphone', glyph: 'phone' },
  'tablet-browser': { label: 'Navigateur sur tablette', glyph: 'tablet' },
  browser: { label: 'Navigateur', glyph: 'browser' }
};
var PLAN_LABELS = { free: 'Free', pro: 'Pro', ultra: 'Ultra' };
var ONLINE_MS = 5 * 60 * 1000;

function deviceInfo(dev) { return DEVICE_TYPES[dev.type] || DEVICE_TYPES[dev.kind === 'browser' ? 'browser' : 'appletv']; }

function iconButton(name, label, attrs, danger) {
  return '<button type="button" class="btn btn-icon' + (danger ? ' is-danger' : '') + '" aria-label="' + esc(label) + '" title="' + esc(label) + '" ' + attrs + '>' + icon(name) + '</button>';
}

function deviceRow(dev, revoked) {
  var info = deviceInfo(dev);
  var online = !revoked && dev.lastSeenAtMs && Date.now() - dev.lastSeenAtMs < ONLINE_MS;
  var when = revoked
    ? 'Déconnecté ' + relativeTime(dev.revokedAtMs)
    : (online ? '<span class="online">En ligne</span>' : 'Vu ' + relativeTime(dev.lastSeenAtMs));
  return '<div class="row"><span class="glyph">' + icon(info.glyph) + '</span><div class="row-main">' +
    '<div class="row-title">' + esc(dev.name) + '</div>' +
    '<div class="row-sub">' + esc(info.label) + (dev.model ? ' · ' + esc(dev.model) : '') + (dev.kind === 'tv' ? ' · ' + esc(versionLabel({ version: dev.appVersion, legacyHost: dev.legacyHost })) : '') + '<br>' + when + '</div></div>' +
    (revoked ? '' : '<div class="row-actions">' + iconButton('pencil', 'Renommer', 'data-rename-device="' + esc(dev.id) + '"') +
      iconButton('logout', 'Déconnecter', 'data-revoke="' + esc(dev.id) + '"', true) + '</div>') + '</div>';
}

// The account keeps the best active source: listing them shows why a grant below a paid plan changes nothing.
var SOURCE_LABELS = { apple: 'Achat Apple', stripe: 'Achat web (Stripe)', admin: 'Accordé par l’admin' };
function sourceLine(s) {
  var end = s.expiresAtMs ? (s.active ? 'jusqu’au ' : 'terminé le ') + absoluteTime(s.expiresAtMs) : 'sans fin';
  return (PLAN_LABELS[s.plan] || s.plan) + ' · ' + (SOURCE_LABELS[s.source] || s.source) + ' · ' + end;
}

// Extension URLs often embed the viewer's provider key: only the host shows until the address is clicked.
function addonRow(url, profileId) {
  var host = url;
  try { host = new URL(url).host; } catch (e) {}
  return '<div class="row"><span class="glyph">' + icon('link') + '</span><div class="row-main">' +
    '<div class="row-title">' + esc(host) + '</div><code class="addon-url mono" data-masked="' + esc(host) + '/•••">' + esc(host) + '/•••</code></div>' +
    '<div class="row-actions">' + iconButton('eye', 'Afficher l’adresse complète', 'data-reveal="' + esc(url) + '" aria-pressed="false"') +
    iconButton('trash', 'Retirer l’extension', 'data-remove-addon="' + esc(url) + '" data-addon-profile="' + esc(profileId || '') + '"', true) + '</div></div>';
}

function renderDetail() {
  var d = state.detail;
  var limits = d.limits || {};
  var usage = d.usage || { profiles: d.profiles.length, addons: d.addons.length, tv: 0, browser: 0 };
  var sources = d.sources || [];
  var winner = sources.filter(function (s) { return s.active && s.plan === d.plan; })[0];
  var tvCap = limits.maxTVSessions != null && usage.tv >= limits.maxTVSessions;
  $('#drawer-title').textContent = d.email;

  var planOptions = ['free', 'pro', 'ultra'].map(function (p) {
    return '<label><input type="radio" name="plan" value="' + p + '"' + (d.plan === p ? ' checked' : '') + '>' + PLAN_LABELS[p] + '</label>';
  }).join('');
  var revoked = d.recentlyRevoked || [];
  var summary =
    '<div class="summary"><div class="summary-plan"><span class="badge badge-' + esc(d.plan) + '">' + esc(PLAN_LABELS[d.plan] || d.plan) + '</span>' +
    (winner ? '<span class="muted">' + esc(SOURCE_LABELS[winner.source] || winner.source) + (winner.expiresAtMs ? ' · jusqu’au ' + absoluteTime(winner.expiresAtMs) : '') + '</span>' : '') + '</div>' +
    '<p class="muted">' + esc(d.nickname || 'Foyer sans nom') + ' · ' + usage.profiles + ' profil(s) · ' + d.devices.length + ' appareil(s) · ' + usage.addons + ' extension(s)</p></div>';

  $('#drawer-body').innerHTML =
    summary +

    '<form class="card form-stack" id="plan-form"><h3 class="title-md">Formule</h3>' +
    '<div class="seg" role="radiogroup" aria-label="Formule">' + planOptions + '</div>' +
    '<label class="field"><span>Expiration (facultatif)</span><input type="date" id="plan-expiry" value="' + dateInputValue(d.planExpiresAtMs) + '"></label>' +
    '<div><button class="btn btn-primary" type="submit">Appliquer la formule</button></div>' +
    (sources.length ? '<details class="fold"><summary>Sources de la formule (' + sources.length + ')</summary><ul class="sources">' +
      sources.map(function (s) {
        return '<li' + (s.active ? '' : ' class="muted"') + '><span>' + esc(sourceLine(s)) + '</span>' +
          iconButton('trash', 'Retirer cette source', 'data-remove-source="' + esc(s.source) + '"', true) + '</li>';
      }).join('') +
      '</ul><p class="muted">La meilleure source active s’applique : un achat passe avant un accord de l’admin.</p></details>' : '') +
    '</form>' +

    '<div><div class="section-title"><h3 class="title-md">Appareils</h3>' + (d.devices.length ? '<button class="btn btn-sm btn-quiet" id="sign-out-all">' + icon('logout') + 'Tout déconnecter</button>' : '') + '</div>' +
    '<p class="muted quota-line">Appareils Apple ' + usage.tv + (limits.maxTVSessions == null ? ' · illimité' : ' / ' + limits.maxTVSessions) + ' · Navigateurs ' + usage.browser + '</p>' +
    (tvCap ? '<p class="quota-note" data-tone="warn">Limite atteinte : une nouvelle connexion d’app déconnecte la plus ancienne.</p>' : '') +
    '<div class="list">' + (d.devices.length ? d.devices.map(function (dev) { return deviceRow(dev, false); }).join('') : '<p class="empty">Aucun appareil connecté.</p>') + '</div>' +
    (revoked.length ? '<details class="fold"><summary>Déconnectés récemment (' + revoked.length + ')</summary><div class="list revoked">' +
      revoked.map(function (dev) { return deviceRow(dev, true); }).join('') + '</div></details>' : '') +
    '</div>' +

    '<div><h3 class="title-md">Profils</h3><div class="list">' +
      (d.profiles.length ? d.profiles.map(function (p) {
        var own = ((d.profileAddons || {})[p.id] || []).length;
        return '<div class="row">' + avatarHtml(parseAvatar(p)) + '<div class="row-main"><div class="row-title">' + esc(p.name) + '</div>' +
          '<div class="row-sub">' + (own ? own + ' extension(s) propre(s)' : 'Extensions du foyer') + '</div></div>' +
          '<div class="row-actions">' + iconButton('pencil', 'Renommer', 'data-rename-profile="' + esc(p.id) + '"') +
          iconButton('trash', 'Supprimer le profil', 'data-delete-profile="' + esc(p.id) + '"', true) + '</div></div>';
      }).join('') : '<p class="empty">Aucun profil</p>') + '</div></div>' +

    '<div><h3 class="title-md">Extensions</h3>' +
      '<p class="muted addon-scope">' + icon('home') + 'Foyer</p><div class="list">' + (d.addons.length ? d.addons.map(function (u) { return addonRow(u, null); }).join('') : '<p class="empty">Aucune</p>') + '</div>' +
      d.profiles.filter(function (p) { return (d.profileAddons || {})[p.id]; }).map(function (p) {
        return '<p class="muted addon-scope">' + avatarHtml(parseAvatar(p)) + esc(p.name) + ' · remplace la liste du foyer</p><div class="list">' +
          d.profileAddons[p.id].map(function (u) { return addonRow(u, p.id); }).join('') + '</div>';
      }).join('') +
      '<form class="inline-form addon-add" id="addon-form"><label class="field"><span class="sr-only">Adresse de l’extension</span>' +
      '<input id="addon-url" type="url" required placeholder="https://…/manifest.json" class="mono" autocomplete="off" spellcheck="false"></label>' +
      '<label class="field"><span class="sr-only">Pour</span><select id="addon-scope"><option value="">Foyer</option>' +
      d.profiles.map(function (p) { return '<option value="' + esc(p.id) + '">' + esc(p.name) + '</option>'; }).join('') + '</select></label>' +
      '<button class="btn" type="submit">' + icon('plus') + 'Ajouter</button></form></div>' +

    '<details class="fold sensitive"><summary>Actions sensibles</summary>' +
    '<div class="card"><div class="card-head" style="margin:0"><div><h3 class="title-md">Adresse e-mail</h3><p class="muted">' + esc(d.email) + '</p></div>' +
    '<button class="btn" id="change-email">' + icon('pencil') + 'Modifier</button></div></div>' +
    '<form class="card form-stack" id="password-form"><h3 class="title-md">Réinitialiser le mot de passe</h3>' +
    '<p class="muted">Tous les appareils du compte seront déconnectés.</p>' +
    '<div class="inline-form"><label class="field"><span class="sr-only">Nouveau mot de passe</span><input id="reset-password" autocomplete="off" spellcheck="false" minlength="6" required placeholder="Nouveau mot de passe" class="mono"></label>' +
    '<button class="btn" type="button" id="generate-password">' + icon('key') + 'Générer</button></div>' +
    '<div><button class="btn btn-primary" type="submit">Réinitialiser</button></div></form>' +
    '<div class="card danger-zone"><div class="card-head" style="margin:0"><div><h3 class="title-md">Supprimer le compte</h3><p class="muted">Efface le compte et toutes ses données.</p></div>' +
    '<button class="btn btn-danger" id="delete-account">Supprimer</button></div></div></details>' +

    '<p class="muted footer-id">Créé le ' + esc(d.createdAt || '—') + ' · <span class="mono">' + esc(d.id) + '</span></p>';
}

function refreshAfter(message) {
  toast(message, 'success');
  loadAccounts();
  return openAccount(state.detail.id);
}

function generatePassword() {
  var alphabet = 'abcdefghjkmnpqrstuvwxyzABCDEFGHJKMNPQRSTUVWXYZ23456789';
  var bytes = crypto.getRandomValues(new Uint8Array(14));
  return Array.prototype.map.call(bytes, function (b) { return alphabet[b % alphabet.length]; }).join('');
}

$('#drawer-body').addEventListener('click', function (e) {
  var d = state.detail;
  if (e.target.closest('#generate-password')) { $('#reset-password').value = generatePassword(); $('#reset-password').select(); return; }
  var reveal = e.target.closest('[data-reveal]');
  if (reveal) {
    var shown = reveal.getAttribute('aria-pressed') !== 'true';
    var code = reveal.closest('.row').querySelector('.addon-url');
    code.textContent = shown ? reveal.dataset.reveal : code.dataset.masked;
    reveal.setAttribute('aria-pressed', String(shown));
    reveal.setAttribute('aria-label', shown ? 'Masquer l’adresse' : 'Afficher l’adresse complète');
    reveal.title = reveal.getAttribute('aria-label');
    return;
  }
  var action = function (path, body, message) {
    return admin(path, { body: Object.assign({ id: d.id }, body) }).then(function (res) {
      if (!res.ok) { toast(res.data.error || 'Action impossible.', 'error'); return; }
      return refreshAfter(message);
    });
  };
  var removeAddon = e.target.closest('[data-remove-addon]');
  if (removeAddon) {
    var addonHost = removeAddon.closest('.row').querySelector('.row-title').textContent;
    confirmAction({ title: 'Retirer « ' + addonHost + ' » ?', body: 'Ses sources disparaissent de ' + (removeAddon.dataset.addonProfile ? 'ce profil' : 'tout le foyer') + ' au prochain pouls. L’adresse (et sa clé) ne pourra pas être retrouvée ici.', confirmLabel: 'Retirer', danger: true }).then(function (ok) {
      if (ok) return action('/api/admin/account/addon/remove', { manifestUrl: removeAddon.dataset.removeAddon, profileId: removeAddon.dataset.addonProfile || null }, 'Extension retirée');
    });
    return;
  }
  var renameProfile = e.target.closest('[data-rename-profile]');
  if (renameProfile) {
    var profile = d.profiles.filter(function (p) { return p.id === renameProfile.dataset.renameProfile; })[0];
    confirmAction({ title: 'Renommer le profil', value: profile.name, hint: 'Nom (40 caractères max)', maxLength: 40, confirmLabel: 'Renommer' }).then(function (name) {
      if (name) return action('/api/admin/account/profile/rename', { profileId: profile.id, name: name }, 'Profil renommé');
    });
    return;
  }
  var deleteProfile = e.target.closest('[data-delete-profile]');
  if (deleteProfile) {
    var doomed = d.profiles.filter(function (p) { return p.id === deleteProfile.dataset.deleteProfile; })[0];
    confirmAction({ title: 'Supprimer le profil « ' + doomed.name + ' » ?', body: 'Sa liste, sa progression et ses extensions seront effacées sur tous les appareils.', confirmLabel: 'Supprimer', danger: true }).then(function (ok) {
      if (ok) return action('/api/admin/account/profile/delete', { profileId: doomed.id }, 'Profil supprimé');
    });
    return;
  }
  var renameDevice = e.target.closest('[data-rename-device]');
  if (renameDevice) {
    var dev = d.devices.filter(function (x) { return x.id === renameDevice.dataset.renameDevice; })[0];
    confirmAction({ title: 'Renommer l’appareil', value: dev.name, hint: 'Nom (32 caractères max)', maxLength: 32, confirmLabel: 'Renommer' }).then(function (name) {
      if (name) return action('/api/admin/account/device/rename', { deviceId: dev.id, name: name }, 'Appareil renommé');
    });
    return;
  }
  if (e.target.closest('#change-email')) {
    confirmAction({ title: 'Modifier l’adresse e-mail', body: 'La connexion se fera avec la nouvelle adresse. Le reçu Stripe garde l’ancienne.', value: d.email, hint: 'Nouvelle adresse', inputType: 'email', confirmLabel: 'Modifier' }).then(function (email) {
      if (email) return action('/api/admin/account/email', { email: email }, 'Adresse modifiée');
    });
    return;
  }
  var revoke = e.target.closest('[data-revoke]');
  if (revoke) {
    withBusy(revoke, function () {
      return admin('/api/admin/account/device/revoke', { body: { id: d.id, deviceId: revoke.dataset.revoke } }).then(function (res) {
        if (!res.ok) { toast(res.data.error || 'Action impossible.', 'error'); return; }
        return refreshAfter('Appareil déconnecté');
      });
    });
    return;
  }
  var removeSource = e.target.closest('[data-remove-source]');
  if (removeSource) {
    var source = (d.sources || []).filter(function (s) { return s.source === removeSource.dataset.removeSource; })[0];
    var warning = source.source === 'apple'
      ? 'Apple ne sera pas prévenu : l’abonnement continue d’être facturé, et la source revient à son prochain renouvellement.'
      : source.source === 'stripe' ? 'Seulement pour un achat web terminé ou remboursé.' : 'L’accord de l’admin sera supprimé.';
    confirmAction({ title: 'Retirer « ' + sourceLine(source) + ' » ?', body: warning, confirmLabel: 'Retirer', danger: true }).then(function (ok) {
      if (!ok) return;
      return admin('/api/admin/account/source/remove', { body: { id: d.id, source: source.source } }).then(function (res) {
        if (!res.ok) { toast(res.data.error || 'Action impossible.', 'error'); return; }
        return refreshAfter('Source retirée : le compte est ' + PLAN_LABELS[res.data.plan]);
      });
    });
    return;
  }
  if (e.target.closest('#sign-out-all')) {
    confirmAction({ title: 'Déconnecter tous les appareils ?', body: d.email + ' devra se reconnecter partout.', confirmLabel: 'Tout déconnecter', danger: true }).then(function (ok) {
      if (!ok) return;
      return admin('/api/admin/account/sign-out', { body: { id: d.id } }).then(function (res) {
        if (!res.ok) { toast(res.data.error || 'Action impossible.', 'error'); return; }
        return refreshAfter(res.data.revoked + ' appareil(s) déconnecté(s)');
      });
    });
    return;
  }
  if (e.target.closest('#delete-account')) {
    confirmAction({ title: 'Supprimer ce compte ?', body: 'Profils, listes, extensions et appareils seront effacés. Action irréversible.', confirmLabel: 'Supprimer définitivement', danger: true, requireText: d.email }).then(function (ok) {
      if (!ok) return;
      return admin('/api/admin/account/delete', { body: { id: d.id } }).then(function (res) {
        if (!res.ok) { toast(res.data.error || 'Suppression impossible.', 'error'); return; }
        closeDialog($('#account-drawer'));
        toast('Compte supprimé', 'success');
        loadAccounts();
      });
    });
  }
});

$('#drawer-body').addEventListener('submit', function (e) {
  e.preventDefault();
  var d = state.detail;
  if (e.target.id === 'plan-form') {
    var plan = $('input[name=plan]:checked', e.target).value;
    var expiry = $('#plan-expiry').value;
    // The plan ends at the end of the chosen day, local time.
    var expiresAtMs = expiry ? new Date(expiry + 'T23:59:59').getTime() : null;
    withBusy(e.submitter, function () {
      return admin('/api/admin/account/plan', { body: { id: d.id, plan: plan, expiresAtMs: expiresAtMs } }).then(function (res) {
        if (!res.ok) { toast(res.data.error || 'Action impossible.', 'error'); return; }
        // A purchase outranks a grant: say so instead of "mis à jour" when the plan shown is not the one chosen.
        if (res.data.plan === plan) return refreshAfter('Formule mise à jour');
        var reason = { apple: 'un achat Apple', stripe: 'un achat web', admin: 'un accord de l’admin' }[res.data.planSource] || 'une autre source';
        toast((plan === 'free' ? 'Accord retiré' : PLAN_LABELS[plan] + ' accordé') + ', mais le compte reste ' + PLAN_LABELS[res.data.plan] +
          ' : ' + reason + ' actif' + (res.data.planExpiresAtMs ? ' jusqu’au ' + absoluteTime(res.data.planExpiresAtMs) : '') + ' passe avant.');
        loadAccounts();
        return openAccount(d.id);
      });
    });
  }
  if (e.target.id === 'addon-form') {
    withBusy(e.submitter, function () {
      return admin('/api/admin/account/addon/add', { body: { id: d.id, manifestUrl: $('#addon-url').value.trim(), profileId: $('#addon-scope').value || null } }).then(function (res) {
        if (!res.ok) { toast(res.data.error || 'Action impossible.', 'error'); return; }
        return refreshAfter('Extension ajoutée');
      });
    });
  }
  if (e.target.id === 'password-form') {
    var password = $('#reset-password').value;
    if (password.length < 6) { toast('6 caractères minimum.', 'error'); return; }
    confirmAction({ title: 'Réinitialiser le mot de passe ?', body: 'Communiquez le nouveau mot de passe à ' + d.email + '. Ses appareils seront déconnectés.', confirmLabel: 'Réinitialiser' }).then(function (ok) {
      if (!ok) return;
      return admin('/api/admin/account/password', { body: { id: d.id, newPassword: password } }).then(function (res) {
        if (!res.ok) { toast(res.data.error || 'Action impossible.', 'error'); return; }
        return refreshAfter('Mot de passe réinitialisé');
      });
    });
  }
});

state.token = readToken();
if (state.token) showConsole(); else showLogin();
`;

export function renderAdminPortal(): string {
  return renderPage({ title: 'Plaid — Administration', styles, body, script });
}
