/**
 * Admin console, served at `/admin`. Talks only to `/api/admin/*` (see `admin.ts`).
 * The admin token lives in sessionStorage: closing the tab ends the admin session.
 */

import { renderPage, icon } from './ui-kit.ts';

const styles = String.raw`
.auth { min-height: 100dvh; display: grid; place-items: center; padding: 32px 16px; }
.auth-card { width: min(380px, 100%); display: grid; gap: 24px; }
.topbar { position: sticky; top: 0; z-index: 10; height: 60px; padding: 0 16px; display: flex; align-items: center; justify-content: space-between; background: rgb(20 20 20 / 0.8); backdrop-filter: blur(20px) saturate(160%); -webkit-backdrop-filter: blur(20px) saturate(160%); }
.wrap { max-width: 1120px; margin: 0 auto; padding: 16px 16px 48px; }
.stats { display: grid; grid-template-columns: repeat(2, 1fr); gap: 12px; margin: 8px 0 24px; }
.stat { background: var(--panel); border-radius: var(--r-lg); padding: 16px 18px; }
.stat strong { display: block; font-size: 26px; font-weight: 700; letter-spacing: -0.02em; font-variant-numeric: tabular-nums; }
.search { position: relative; margin-bottom: 12px; }
.search .icon { position: absolute; left: 14px; top: 12px; color: var(--text-3); }
.search input { padding-left: 42px; }
.acc-cols { display: none; }
.acc-row { display: grid; grid-template-columns: minmax(0, 1fr) auto; gap: 4px 12px; align-items: center; padding: 14px 16px; }
.acc-row + .acc-row { box-shadow: 0 -1px 0 var(--line); }
.acc-meta { grid-column: 1 / -1; display: flex; gap: 12px; font-size: 13px; color: var(--text-3); }
@media (min-width: 760px) {
  .topbar { padding: 0 32px; }
  .wrap { padding: 32px; }
  .stats { grid-template-columns: repeat(5, 1fr); }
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
.drawer .list .row { padding: 14px 14px; gap: 12px; align-items: flex-start; }
.drawer .list .row + .row { box-shadow: 0 -1px 0 var(--line-strong); }
.drawer .row-title { font-size: 15px; font-weight: 600; color: var(--text); }
.drawer .row-sub { color: var(--text-2); white-space: normal; overflow: visible; text-overflow: unset; line-height: 1.45; }
.drawer .glyph { background: rgb(255 255 255 / 0.1); color: var(--text); }
.drawer .card { background: var(--panel-raised); border: 1px solid var(--line-strong); padding: 18px; border-radius: var(--r-md); }
.drawer .quota { display: grid; gap: 14px; padding: 16px; border-radius: var(--r-md); background: var(--panel-raised); border: 1px solid var(--line-strong); }
.drawer .quota-note { font-size: 14px; line-height: 1.45; color: var(--text-2); }
.drawer .quota-note[data-tone="warn"] { color: #f0d78c; }
.drawer .kind { display: inline-flex; align-items: center; height: 22px; padding: 0 8px; margin-left: 8px; border-radius: 6px; font-size: 12px; font-weight: 600; background: rgb(255 255 255 / 0.12); color: var(--text); vertical-align: middle; }
.drawer .addon-url { padding: 10px 12px; font-size: 13px; line-height: 1.4; color: var(--text-2); border-radius: 8px; background: rgb(0 0 0 / 0.25); overflow-wrap: anywhere; }
.drawer .addon-url + .addon-url { margin-top: 8px; }
.drawer .revoked .row-title { color: var(--text-2); }
.topbar-actions { display: flex; gap: 8px; align-items: center; }
.metrics-title { margin: 24px 0 10px; }
#metrics-caption, #funnel-caption { margin: 8px 0 24px; }
.downloads { display: grid; gap: 12px; margin-top: 32px; }
.downloads .row { padding: 12px 14px; gap: 12px; align-items: center; }
.downloads .row-title { font-size: 14px; overflow-wrap: anywhere; }
.reports { display: grid; gap: 12px; margin-top: 32px; }
.reports .row { align-items: flex-start; gap: 12px; }
.reports .report-text { white-space: pre-wrap; overflow-wrap: anywhere; font-size: 14px; }
.reports .report-frames { margin-top: 6px; font-size: 12px; color: var(--text-3); white-space: pre-wrap; overflow-wrap: anywhere; }
.reports .done .report-text { color: var(--text-3); }
.reports select { background: var(--panel-raised); color: var(--text); border: 0; border-radius: 8px; padding: 6px 8px; font: inherit; font-size: 13px; }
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
    <span class="brand"><span class="brand-mark">P</span>Plaid <small>Admin</small></span>
    <div><h1 class="title-xl">Administration</h1><p class="muted">Accès réservé à l’opérateur du service.</p></div>
    <form id="login-form" class="form-stack">
      <input type="text" autocomplete="username" value="admin" hidden>
      <label class="field"><span>Mot de passe administrateur</span><input id="admin-password" type="password" autocomplete="current-password" required></label>
      <p id="login-error" class="form-error" role="alert" hidden></p>
      <button id="login-submit" class="btn btn-primary btn-block" type="submit">${icon('shield')}Ouvrir la console</button>
    </form>
  </div>
</main>

<div id="console-screen" hidden>
  <header class="topbar">
    <span class="brand"><span class="brand-mark">P</span>Plaid <small>Admin</small></span>
    <span class="topbar-actions"><button class="btn btn-sm btn-quiet" id="test-alert">Tester l’alerte de vente</button>
    <button class="btn btn-sm btn-quiet" id="admin-logout">${icon('logout')}Quitter</button></span>
  </header>
  <main class="wrap">
    <h1 class="title-xl">Comptes</h1>
    <div class="stats" id="stats"></div>
    <h2 class="title-md metrics-title">30 derniers jours</h2>
    <div class="stats" id="metrics"></div>
    <p class="faint" id="metrics-caption"></p>
    <h2 class="title-md metrics-title">Parcours, 30 derniers jours</h2>
    <div class="stats" id="funnel"></div>
    <p class="faint" id="funnel-caption">Chaque étape est comptée une fois par appareil. Lectures en échec : aucune source n’a pu être lue.</p>
    <label class="field search"><span class="sr-only">Rechercher</span>${icon('search')}<input id="search" type="search" placeholder="Rechercher par e-mail ou nom de foyer" autocomplete="off"></label>
    <div class="list">
      <div class="acc-cols"><span>Compte</span><span>Formule</span><span>Profils</span><span>Appareils</span><span>Ext.</span><span>Dernière activité</span><span></span></div>
      <div id="accounts"></div>
    </div>
    <p class="faint" id="list-caption" style="margin-top:12px"></p>

    <section class="card reports" aria-labelledby="reports-title">
      <h2 class="title-md" id="reports-title">Signalements</h2>
      <div class="seg" id="report-kinds" role="radiogroup" aria-label="Type de signalement">
        <label><input type="radio" name="report-kind" value="" checked>Tous</label>
        <label><input type="radio" name="report-kind" value="bug">Problèmes</label>
        <label><input type="radio" name="report-kind" value="idea">Idées</label>
        <label><input type="radio" name="report-kind" value="crash">Plantages</label>
      </div>
      <div class="list" id="reports"></div>
    </section>

    <section class="card downloads" aria-labelledby="downloads-title">
      <h2 class="title-md" id="downloads-title">Téléchargements autorisés sur iPhone</h2>
      <p class="muted">Seules les sources de ces extensions peuvent être enregistrées hors ligne. App Store : uniquement des contenus libres de droits ou dont vous détenez les droits.</p>
      <div class="list" id="download-prefixes"></div>
      <form class="inline-form" id="download-form"><label class="field"><span class="sr-only">Adresse de l’extension</span><input id="download-prefix" type="url" required placeholder="https://exemple.org/extension" class="mono"></label>
      <button class="btn" type="submit">${icon('plus')}Autoriser</button></form>
    </section>
  </main>
</div>

<dialog id="account-drawer" class="sheet drawer" aria-labelledby="drawer-title">
  <div class="sheet-head"><h2 id="drawer-title" class="title-md">Compte</h2><button class="btn btn-icon" data-close aria-label="Fermer">${icon('close')}</button></div>
  <div class="sheet-body" id="drawer-body"></div>
</dialog>
`;

const script = String.raw`
var TOKEN_KEY = 'plaid_admin_token';
var state = { token: null, detail: null, query: '' };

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
  $('#console-screen').hidden = true;
  $('#login-screen').hidden = false;
  $('#login-error').hidden = !message;
  $('#login-error').textContent = message || '';
  $('#admin-password').focus();
}
function showConsole() {
  $('#login-screen').hidden = true;
  $('#console-screen').hidden = false;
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
$('#admin-logout').addEventListener('click', function () { showLogin(); });

function renderDownloads(prefixes) {
  $('#download-prefixes').innerHTML = prefixes.length ? prefixes.map(function (p) {
    return '<div class="row"><div class="row-main"><div class="row-title mono">' + esc(p) + '</div></div>' +
      '<button class="btn btn-sm btn-quiet" data-disallow="' + esc(p) + '">Retirer</button></div>';
  }).join('') : '<p class="empty">Aucune extension : le bouton Télécharger est masqué partout.</p>';
}
function loadMetrics() {
  return admin('/api/admin/metrics?days=30').then(function (res) {
    if (!res.ok) return;
    var m = res.data;
    var pct = function (v) { return v == null ? '—' : v + ' %'; };
    $('#metrics').innerHTML = stat('Nouveaux comptes', m.newAccounts) + stat('Offres vues (apps)', m.paywallViews) + stat('Ventes réelles', m.sales) +
      stat('Conversion', pct(m.conversionPercent)) + stat('Part de Pro', pct(m.proSharePercent)) +
      stat('Essais gratuits', m.trials) + stat('Paiements web lancés', m.checkoutsStarted) + stat('Bloqués par une limite', m.limitKicks);
    $('#funnel').innerHTML = stat('Premières ouvertures', m.firstOpens) + stat('Nouveaux comptes', m.newAccounts) +
      stat('Premières lectures', m.firstPlays) + stat('Ouverture → lecture', pct(m.firstPlayPercent)) +
      stat('Offres vues', m.paywallViews) + stat('Essais gratuits', m.trials) + stat('Ventes réelles', m.sales) +
      stat('Lectures en échec', m.playFailures);
    $('#metrics-caption').textContent = 'Ventes sans les essais en cours. Conversion : comptes payants sur nouveaux comptes. Achats de test à part : ' + m.testSales + '.';
  });
}
var REPORT_KINDS = { bug: 'Problème', idea: 'Idée', crash: 'Plantage' };
var REPORT_STATUSES = { new: 'Nouveau', doing: 'En cours', done: 'Fait' };
function reportRow(r) {
  var d = r.detail || {};
  var origin = [d.platform, d.appVersion, d.device, d.os].filter(Boolean).join(' · ');
  var options = Object.keys(REPORT_STATUSES).map(function (key) {
    return '<option value="' + key + '"' + (key === r.status ? ' selected' : '') + '>' + REPORT_STATUSES[key] + '</option>';
  }).join('');
  return '<div class="row' + (r.status === 'done' ? ' done' : '') + '"><div class="row-main">' +
    '<div class="row-sub"><span class="badge">' + REPORT_KINDS[r.kind] + '</span> ' + esc(relativeTime(r.atMs)) + (origin ? ' · ' + esc(origin) : '') + '</div>' +
    '<div class="report-text">' + esc(r.message) + '</div>' +
    (d.frames && d.frames.length ? '<details><summary class="faint">Pile d’appels</summary><div class="report-frames mono">' + esc(d.frames.join('\n')) + '</div></details>' : '') +
    (r.replyTo ? '<div class="row-sub">Répondre à <a href="mailto:' + esc(r.replyTo) + '">' + esc(r.replyTo) + '</a></div>' : '') +
    '</div><select data-report="' + r.id + '" aria-label="Statut">' + options + '</select></div>';
}
function loadReports() {
  var kind = document.querySelector('input[name="report-kind"]:checked').value;
  return admin('/api/admin/reports?kind=' + kind).then(function (res) {
    if (!res.ok) return;
    $('#reports').innerHTML = res.data.reports.length ? res.data.reports.map(reportRow).join('') : '<p class="empty">Aucun signalement.</p>';
  });
}
$('#report-kinds').addEventListener('change', loadReports);
$('#reports').addEventListener('change', function (e) {
  var select = e.target.closest('[data-report]');
  if (!select) return;
  admin('/api/admin/report/status', { body: { id: Number(select.dataset.report), status: select.value } }).then(function (res) {
    if (!res.ok) { toast(res.data.error || 'Action impossible.', 'error'); }
    loadReports();
  });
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
function stat(label, value) { return '<div class="stat"><span class="faint">' + label + '</span><strong>' + value + '</strong></div>'; }

function loadAccounts() {
  return admin('/api/admin/accounts?q=' + encodeURIComponent(state.query)).then(function (res) {
    if (!res.ok) return;
    var t = res.data.totals;
    $('#stats').innerHTML = stat('Comptes', t.accounts) + stat('Free', t.free) + stat('Pro', t.pro) + stat('Ultra', t.ultra) + stat('Appareils actifs', t.devices);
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

function deviceRow(dev, revoked) {
  var info = deviceInfo(dev);
  var online = !revoked && dev.lastSeenAtMs && Date.now() - dev.lastSeenAtMs < ONLINE_MS;
  var when = revoked
    ? 'Déconnecté ' + relativeTime(dev.revokedAtMs)
    : (online ? '<span class="online">En ligne</span>' : 'Vu ' + relativeTime(dev.lastSeenAtMs));
  return '<div class="row"><span class="glyph">' + icon(info.glyph) + '</span><div class="row-main">' +
    '<div class="row-title">' + esc(dev.name) + '</div>' +
    '<div class="row-sub">' + esc(info.label) + (dev.model ? ' · ' + esc(dev.model) : '') + '<br>' + when + '</div></div>' +
    (revoked ? '' : '<button class="btn btn-sm btn-quiet" data-revoke="' + esc(dev.id) + '">Déconnecter</button>') + '</div>';
}

// The account keeps the best active source: listing them shows why a grant below a paid plan changes nothing.
var SOURCE_LABELS = { apple: 'Achat Apple', stripe: 'Achat web (Stripe)', admin: 'Accordé par l’admin' };
function sourceLine(s) {
  var end = s.expiresAtMs ? (s.active ? 'jusqu’au ' : 'terminé le ') + absoluteTime(s.expiresAtMs) : 'sans fin';
  return (PLAN_LABELS[s.plan] || s.plan) + ' · ' + (SOURCE_LABELS[s.source] || s.source) + ' · ' + end;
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
          '<button class="btn btn-sm btn-quiet" type="button" data-remove-source="' + esc(s.source) + '">Retirer</button></li>';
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

    '<div class="compact"><h3 class="title-md">Profils</h3><div class="chips">' +
      (d.profiles.length ? d.profiles.map(function (p) { return '<span class="chip">' + esc(p.name) + '</span>'; }).join('') : '<span class="muted">Aucun profil</span>') + '</div></div>' +
    '<div class="compact"><h3 class="title-md">Extensions</h3>' + (d.addons.length
      ? '<details class="fold"><summary>' + d.addons.length + ' extension(s)</summary>' + d.addons.map(function (u) { return '<div class="addon-url mono">' + esc(u) + '</div>'; }).join('') + '</details>'
      : '<span class="muted">Aucune extension</span>') + '</div>' +

    '<details class="fold sensitive"><summary>Actions sensibles</summary>' +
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
