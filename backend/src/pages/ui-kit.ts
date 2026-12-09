/**
 * Shared design system for the web pages (account portal and admin console):
 * tokens, components, icons and the small client runtime both pages build on.
 * Tokens mirror `Sources/Design/Theme.swift` so the web reads as the same product as the TV app.
 *
 * Client code lives in `String.raw` blocks: no backticks and no `${` inside them.
 */

/**
 * The app icon (ADR 0029), same geometry as `scripts/generate-brand-assets.swift`: a television crossed by one red
 * thread on near-black. Inline SVG so every page and the tab icon share it without an image request.
 */
export const BRAND_SVG = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100"><rect width="100" height="100" rx="22" fill="#0b0b0c"/>' +
  '<rect x="24" y="30" width="52" height="36" rx="9" fill="none" stroke="#fff" stroke-width="4"/><rect x="38" y="74" width="24" height="4" rx="2" fill="#fff"/>' +
  '<rect x="13" y="44.5" width="74" height="8" rx="4" fill="#0b0b0c"/><rect x="14" y="46" width="72" height="5" rx="2.5" fill="#e50914"/></svg>';
/** The mark beside the product name in a page header. */
export const brandMark = `<span class="brand-mark" aria-hidden="true">${BRAND_SVG}</span>`;
/** `<link>` for the browser tab. */
export const faviconLink = `<link rel="icon" type="image/svg+xml" href="data:image/svg+xml,${encodeURIComponent(BRAND_SVG)}">`;

export const ICONS: Record<string, string> = {
  home: '<path d="M3.5 10.5 12 3.5l8.5 7"/><path d="M5.5 9v11h13V9"/>',
  users: '<circle cx="9" cy="8" r="3.5"/><path d="M2.5 20c.6-3.6 3.3-5.5 6.5-5.5s5.9 1.9 6.5 5.5"/><path d="M16 4.6a3.5 3.5 0 0 1 0 6.8M18 14.8c2 .7 3.2 2.5 3.5 5.2"/>',
  // A screen playing something: the earlier plain rectangle read as a computer monitor.
  tv: '<rect x="2.5" y="4" width="19" height="13" rx="2"/><path d="M10.2 8v5l4.3-2.5z"/><path d="M7.5 20.5h9"/>',
  phone: '<rect x="7" y="2.5" width="10" height="19" rx="2.5"/><path d="M11 18.5h2"/>',
  tablet: '<rect x="4.5" y="2.5" width="15" height="19" rx="2"/><path d="M11 18.5h2"/>',
  browser: '<rect x="4" y="5" width="16" height="11" rx="1.5"/><path d="M2 19h20"/>',
  blocks: '<rect x="3.5" y="3.5" width="7" height="7" rx="1.5"/><rect x="13.5" y="3.5" width="7" height="7" rx="1.5"/><rect x="3.5" y="13.5" width="7" height="7" rx="1.5"/><path d="M17 13.5v7M13.5 17h7"/>',
  user: '<circle cx="12" cy="8" r="4"/><path d="M4 20.5c.8-4 4-6 8-6s7.2 2 8 6"/>',
  plus: '<path d="M12 5v14M5 12h14"/>',
  trash: '<path d="M4 7h16M9.5 7V4.5h5V7M6.5 7l1 13h9l1-13"/>',
  pencil: '<path d="M4 20h4L19 9l-4-4L4 16z"/><path d="m13.5 6.5 4 4"/>',
  logout: '<path d="M14 4h4a2 2 0 0 1 2 2v12a2 2 0 0 1-2 2h-4"/><path d="M10 16l-4-4 4-4M6 12h10"/>',
  eye: '<path d="M2.5 12S6 5.5 12 5.5 21.5 12 21.5 12 18 18.5 12 18.5 2.5 12 2.5 12z"/><circle cx="12" cy="12" r="3"/>',
  check: '<path d="m5 12.5 4.5 4.5L19 7.5"/>',
  link: '<path d="M10 14a4.5 4.5 0 0 0 6.4 0l3-3a4.5 4.5 0 0 0-6.4-6.4l-1 1"/><path d="M14 10a4.5 4.5 0 0 0-6.4 0l-3 3a4.5 4.5 0 0 0 6.4 6.4l1-1"/>',
  shield: '<path d="M12 3 4.5 6v5.5c0 4.6 3.2 8 7.5 9.5 4.3-1.5 7.5-4.9 7.5-9.5V6z"/>',
  search: '<circle cx="11" cy="11" r="6.5"/><path d="m20 20-4.2-4.2"/>',
  close: '<path d="M6 6l12 12M18 6 6 18"/>',
  chevron: '<path d="m9 6 6 6-6 6"/>',
  more: '<circle cx="12" cy="5" r="1.6" fill="currentColor" stroke="none"/><circle cx="12" cy="12" r="1.6" fill="currentColor" stroke="none"/><circle cx="12" cy="19" r="1.6" fill="currentColor" stroke="none"/>',
  spark: '<path d="M12 3.5l2 5.5 5.5 2-5.5 2-2 5.5-2-5.5-5.5-2 5.5-2z"/>',
  key: '<circle cx="8" cy="15" r="4"/><path d="m11 12 8-8M16 7l2.5 2.5"/>',
  reply: '<path d="M10 8 5 12.5l5 4.5"/><path d="M5 12.5h9a5 5 0 0 1 5 5V19"/>',
  chart: '<path d="M4 20V10M10 20V4M16 20v-7M21 20H3"/>',
  inbox: '<path d="M3.5 13.5 6 5h12l2.5 8.5v5.5h-17z"/><path d="M3.5 13.5h5l1 2.5h5l1-2.5h5"/>',
  gear: '<circle cx="12" cy="12" r="3"/><path d="M12 3v2.5M12 18.500V21M3 12h2.500M18.500 12H21M5.600 5.600l1.800 1.800M16.600 16.600l1.800 1.800M5.600 18.400l1.800-1.800M16.600 7.400l1.800-1.800"/>',
};

/** Server-side twin of the client `icon()` helper. */
export function icon(name: string): string {
  return `<svg class="icon" viewBox="0 0 24 24" aria-hidden="true">${ICONS[name] || ''}</svg>`;
}

const styles = String.raw`
:root {
  color-scheme: dark;
  --bg: #141414;
  --panel: #1c1c1e;
  --panel-raised: #252528;
  --line: rgb(255 255 255 / 0.08);
  --line-strong: rgb(255 255 255 / 0.16);
  --text: #f5f5f7;
  --text-2: rgb(255 255 255 / 0.68);
  --text-3: rgb(255 255 255 / 0.5);
  --accent: #e50914;
  --accent-press: #c40812;
  --ok: #46d369;
  --warn: #f5c518;
  --danger: #ff5a52;
  --r-sm: 8px;
  --r-md: 12px;
  --r-lg: 20px;
  --ease-out: cubic-bezier(0.23, 1, 0.32, 1);
  --ease-in-out: cubic-bezier(0.77, 0, 0.175, 1);
  --ease-drawer: cubic-bezier(0.32, 0.72, 0, 1);
  --shadow-pop: 0 1px 0 rgb(255 255 255 / 0.04) inset, 0 24px 48px -12px rgb(0 0 0 / 0.6);
  --press-scale: 0.96;
}
* { box-sizing: border-box; margin: 0; padding: 0; }
html {
  -webkit-text-size-adjust: 100%;
  /* Camera/Safari QR preview sheets are narrower than the phone; clip any bleed. */
  overflow-x: clip;
  max-width: 100%;
}
body {
  background: var(--bg);
  color: var(--text);
  font: 15px/1.5 -apple-system, BlinkMacSystemFont, "SF Pro Text", "Inter", system-ui, sans-serif;
  -webkit-font-smoothing: antialiased;
  -webkit-tap-highlight-color: transparent;
  min-height: 100dvh;
  overflow-x: clip;
  max-width: 100%;
}
body:has(dialog[open]) { overflow: hidden; }
button, input, select { font: inherit; color: inherit; }
a { color: inherit; }
[hidden] { display: none !important; }
.icon { width: 20px; height: 20px; flex: none; fill: none; stroke: currentColor; stroke-width: 1.75; stroke-linecap: round; stroke-linejoin: round; }
.num { font-variant-numeric: tabular-nums; }
.mono { font-family: ui-monospace, "SF Mono", Menlo, monospace; font-size: 13px; }
.muted { color: var(--text-2); }
.faint { color: var(--text-3); font-size: 13px; }
.sr-only { position: absolute; width: 1px; height: 1px; overflow: hidden; clip: rect(0 0 0 0); white-space: nowrap; }

/* Type */
.eyebrow { font-size: 12px; font-weight: 600; letter-spacing: 0.06em; text-transform: uppercase; color: var(--text-3); }
.title-xl { font-size: clamp(26px, 4vw, 32px); line-height: 1.15; font-weight: 700; letter-spacing: -0.02em; text-wrap: balance; }
.title-md { font-size: 17px; line-height: 1.3; font-weight: 600; letter-spacing: -0.01em; }

/* Brand */
.brand { display: inline-flex; align-items: center; gap: 10px; font-weight: 700; font-size: 17px; letter-spacing: -0.01em; text-decoration: none; }
.brand-mark { width: 30px; height: 30px; flex: none; display: block; border-radius: 8px; box-shadow: 0 0 0 1px var(--line-strong); overflow: hidden; }
.brand-mark svg { display: block; width: 100%; height: 100%; }
.brand small { font-weight: 500; color: var(--text-3); font-size: 14px; }

/* Buttons */
.btn {
  display: inline-flex; align-items: center; justify-content: center; gap: 8px;
  min-height: 44px; padding: 0 18px; border-radius: var(--r-md);
  border: 1px solid transparent; cursor: pointer; font-weight: 600; font-size: 15px; white-space: nowrap; text-decoration: none;
  background: var(--panel-raised); color: var(--text);
  transition: background-color 150ms var(--ease-out), opacity 150ms var(--ease-out), scale 140ms var(--ease-out);
}
.btn:not(:disabled):active { scale: var(--press-scale); }
.btn:disabled { opacity: 0.45; cursor: not-allowed; }
/* Primary mirrors TV PillButtonStyle: solid white, not brand red (red = brand/danger). */
.btn-primary { background: #fff; color: #141414; }
.btn-quiet { background: transparent; color: var(--text-2); }
.btn-danger { background: rgb(255 90 82 / 0.12); color: var(--danger); }
.btn-sm { min-height: 36px; padding: 0 12px; font-size: 14px; border-radius: 10px; }
.btn-icon { width: 40px; min-height: 40px; padding: 0; border-radius: 10px; background: transparent; color: var(--text-2); flex: none; }
.btn-icon.is-danger:not(:disabled):hover { background: rgb(255 90 82 / 0.12); color: var(--danger); }
.btn-block { width: 100%; }
@media (hover: hover) and (pointer: fine) {
  .btn:not(:disabled):hover { background: #2e2e32; }
  .btn-primary:not(:disabled):hover { background: #e8e8ed; }
  .btn-quiet:not(:disabled):hover, .btn-icon:not(:disabled):hover { background: rgb(255 255 255 / 0.06); color: var(--text); }
  .btn-danger:not(:disabled):hover { background: rgb(255 90 82 / 0.2); }
}
.btn:focus-visible, .field input:focus-visible, .nav a:focus-visible, .tile:focus-visible, .row-button:focus-visible, .seg label:has(input:focus-visible), .swatch:has(input:focus-visible) {
  outline: 2px solid #fff; outline-offset: 2px;
}
.spinner { width: 16px; height: 16px; border-radius: 50%; border: 2px solid rgb(255 255 255 / 0.3); border-top-color: currentColor; animation: spin 600ms linear infinite; }
@keyframes spin { to { rotate: 360deg; } }

/* Fields */
.field { display: grid; gap: 6px; }
.field > span { font-size: 13px; font-weight: 500; color: var(--text-2); }
.field input, .field select {
  min-height: 44px; width: 100%; padding: 0 14px; border-radius: var(--r-md);
  background: rgb(255 255 255 / 0.05); border: 1px solid var(--line-strong);
  transition: border-color 150ms var(--ease-out), background-color 150ms var(--ease-out);
}
.field input::placeholder { color: var(--text-3); }
.field input:focus { border-color: rgb(255 255 255 / 0.4); background: rgb(255 255 255 / 0.07); outline: none; }
.inline-form { display: flex; flex-wrap: wrap; gap: 8px; align-items: end; }
/* Grow on the cross-free axis only: a 12rem basis in a column form made the pair box ~192px tall. */
.inline-form .field { flex: 1 1 auto; min-width: min(100%, 12rem); }
.inline-form .btn { flex: none; }
.form-stack { display: grid; gap: 14px; }
.form-error { color: var(--danger); font-size: 14px; }

/* Row overflow menu: origin-aware popover, interruptible transitions (not keyframes). */
.menu { position: relative; }
.menu-pop {
  position: absolute; top: calc(100% + 4px); right: 0; z-index: 5; min-width: 180px;
  padding: 6px; border-radius: 12px; background: #2c2c30; box-shadow: var(--shadow-pop);
  display: grid; gap: 2px; overscroll-behavior: contain;
  transform-origin: top right;
  opacity: 0; scale: 0.96; visibility: hidden; pointer-events: none;
  transition:
    opacity 160ms var(--ease-out),
    scale 160ms var(--ease-out),
    visibility 160ms;
}
.menu.is-open .menu-pop {
  opacity: 1; scale: 1; visibility: visible; pointer-events: auto;
  transition-duration: 160ms, 160ms, 0ms;
}
.menu:not(.is-open) .menu-pop {
  transition-duration: 110ms, 110ms, 110ms; /* exit snaps faster than enter */
}
/* Open menus escape .list clipping without fixed coords (fixed breaks under .view transforms). */
.list:has(.menu.is-open) { overflow: visible; z-index: 4; }
.menu-item {
  display: flex; align-items: center; gap: 10px; width: 100%; min-height: 40px; padding: 0 12px;
  border: 0; border-radius: 8px; background: transparent; color: var(--text); font: inherit; font-weight: 500;
  text-align: left; cursor: pointer;
  transition: background-color 120ms var(--ease-out);
}
.menu-item:active { background: rgb(255 255 255 / 0.1); }
.menu-item .icon { width: 18px; height: 18px; color: var(--text-2); }
.menu-item.is-danger { color: var(--danger); }
.menu-item.is-danger .icon { color: var(--danger); }
.menu-item.is-danger:active { background: rgb(255 90 82 / 0.18); }
@media (hover: hover) and (pointer: fine) {
  .menu-item:hover { background: rgb(255 255 255 / 0.08); }
  .menu-item.is-danger:hover { background: rgb(255 90 82 / 0.14); }
}
.menu-item:focus-visible { outline: 2px solid #fff; outline-offset: -2px; }

/* Surfaces */
.card { background: var(--panel); border-radius: var(--r-lg); padding: 20px; min-width: 0; }
.card + .card, .stack > * + * { margin-top: 16px; }
.card-head { display: flex; flex-wrap: wrap; align-items: center; justify-content: space-between; gap: 12px; margin-bottom: 16px; min-width: 0; }
.card-head > div { min-width: 0; flex: 1 1 auto; }
.card-head p { margin-top: 2px; }
.list { position: relative; background: var(--panel); border-radius: var(--r-lg); overflow: hidden; }
.row { display: flex; align-items: center; gap: 14px; padding: 14px 16px; min-height: 64px; }
.row + .row { box-shadow: 0 -1px 0 var(--line); }
.row-main { flex: 1; min-width: 0; }
.row-title { font-weight: 500; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
.row-sub { font-size: 13px; color: var(--text-3); overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
.row-actions { display: flex; gap: 4px; flex: none; }
.row-button { width: 100%; text-align: left; background: none; border: 0; cursor: pointer; transition: background-color 120ms var(--ease-out); }
@media (hover: hover) and (pointer: fine) { .row-button:hover { background: rgb(255 255 255 / 0.03); } }
.glyph { width: 40px; height: 40px; border-radius: 10px; background: rgb(255 255 255 / 0.06); display: grid; place-items: center; color: var(--text-2); flex: none; }
.danger-zone { box-shadow: inset 0 0 0 1px rgb(255 90 82 / 0.25); background: transparent; }
.empty { padding: 32px 20px; text-align: center; color: var(--text-3); font-size: 14px; }

/* Badges & meters */
.badge { display: inline-flex; align-items: center; height: 22px; padding: 0 8px; border-radius: 6px; font-size: 12px; font-weight: 600; background: rgb(255 255 255 / 0.08); color: var(--text-2); }
.badge-pro { background: rgb(229 9 20 / 0.16); color: #ff6b70; }
.badge-ultra { background: rgb(245 197 24 / 0.14); color: var(--warn); }
.badge-ok { background: rgb(70 211 105 / 0.14); color: var(--ok); }
/* min(100%, …) keeps auto-fit from forcing a column wider than the QR preview sheet. */
.meters { display: grid; grid-template-columns: repeat(auto-fit, minmax(min(100%, 130px), 1fr)); gap: 16px 20px; }
.meter-label { display: flex; justify-content: space-between; font-size: 13px; color: var(--text-2); margin-bottom: 8px; }
.meter-track { height: 4px; border-radius: 2px; background: rgb(255 255 255 / 0.08); overflow: hidden; }
.meter-fill { height: 100%; border-radius: 2px; background: var(--text); transform-origin: left; transition: scale 280ms var(--ease-out); }

/* Segmented control */
.seg { display: flex; padding: 3px; gap: 2px; background: rgb(255 255 255 / 0.06); border-radius: 11px; }
.seg label { flex: 1; text-align: center; padding: 8px 10px; border-radius: 8px; font-size: 14px; font-weight: 500; color: var(--text-2); cursor: pointer; transition: background-color 150ms var(--ease-out), color 150ms var(--ease-out); }
.seg input { position: absolute; opacity: 0; pointer-events: none; }
.seg label:has(input:checked) { background: var(--panel-raised); color: var(--text); box-shadow: 0 1px 3px rgb(0 0 0 / 0.4); }

/* Dialogs: bottom sheet on phones, centered card on wide screens. Exit is faster than enter. */
dialog.sheet {
  margin: auto 0 0; width: 100%; max-width: 100%; max-height: 92dvh;
  background: var(--panel); color: var(--text); border: 0; border-radius: 20px 20px 0 0;
  padding: 0 0 env(safe-area-inset-bottom); box-shadow: var(--shadow-pop);
  overflow: auto; overscroll-behavior: contain;
  opacity: 0; transform: translateY(100%);
  transition: opacity 150ms ease-out, transform 200ms var(--ease-out), overlay 200ms allow-discrete, display 200ms allow-discrete;
}
dialog.sheet[open] { opacity: 1; transform: none; transition-duration: 200ms, 350ms, 350ms, 350ms; transition-timing-function: ease-out, var(--ease-drawer); }
@starting-style { dialog.sheet[open] { opacity: 0; transform: translateY(100%); } }
dialog.sheet::backdrop { background: rgb(0 0 0 / 0); transition: background-color 180ms var(--ease-out), overlay 180ms allow-discrete, display 180ms allow-discrete; }
dialog.sheet[open]::backdrop { background: rgb(0 0 0 / 0.6); }
@starting-style { dialog.sheet[open]::backdrop { background: rgb(0 0 0 / 0); } }
.sheet-head { position: sticky; top: 0; z-index: 1; display: flex; align-items: center; justify-content: space-between; gap: 12px; padding: 18px 20px 12px; background: var(--panel); }
.sheet-body { padding: 4px 20px 20px; display: grid; gap: 16px; }
.sheet-foot { display: flex; gap: 8px; justify-content: flex-end; padding: 0 20px 20px; }
.sheet-foot .spacer { flex: 1; }
@media (min-width: 640px) {
  dialog.sheet { margin: auto; width: min(460px, calc(100% - 32px)); border-radius: var(--r-lg); padding: 0; transform: translateY(8px) scale(0.98); }
  @starting-style { dialog.sheet[open] { transform: translateY(8px) scale(0.98); } }
  dialog.sheet.drawer { margin: 0 0 0 auto; height: 100dvh; max-height: 100dvh; width: min(520px, 100%); border-radius: 0; transform: translateX(32px); }
  dialog.sheet.drawer[open] { transform: none; }
  @starting-style { dialog.sheet.drawer[open] { transform: translateX(32px); } }
}

/* Toast */
.toast {
  position: fixed;
  inset: auto max(16px, env(safe-area-inset-right)) calc(24px + env(safe-area-inset-bottom)) max(16px, env(safe-area-inset-left));
  margin: 0 auto; border: 0; color: var(--text);
  width: max-content; max-width: calc(100% - 32px - env(safe-area-inset-left) - env(safe-area-inset-right));
  overflow: visible;
  display: flex; align-items: center; gap: 10px; padding: 12px 16px; border-radius: 14px;
  background: #2c2c30; box-shadow: var(--shadow-pop); font-size: 14px; font-weight: 500;
  opacity: 0; transform: translateY(10px) scale(0.96); pointer-events: none;
  transition: opacity 140ms var(--ease-out), transform 140ms var(--ease-out);
}
.toast.is-visible { opacity: 1; transform: none; transition-duration: 200ms; }
.toast[data-tone="error"] { color: #ffb4b0; }
.toast[data-tone="success"] .icon { color: var(--ok); }

/* View entrance: only on navigation, never on high-frequency actions. */
.view { animation: view-in 220ms var(--ease-out) both; }
@keyframes view-in { from { opacity: 0; transform: translateY(6px); } }

@media (prefers-reduced-motion: reduce) {
  dialog.sheet, dialog.sheet[open], .toast, .toast.is-visible { transform: none !important; }
  @starting-style { dialog.sheet[open] { transform: none; } }
  .view { animation-name: view-fade; }
  .meter-fill { transition: none; }
  .btn:not(:disabled):active { scale: 1; }
  .menu-pop, .menu.is-open .menu-pop, .menu:not(.is-open) .menu-pop {
    scale: 1; transition: opacity 120ms var(--ease-out), visibility 120ms;
  }
}
@keyframes view-fade { from { opacity: 0; } }
`;

const runtime = String.raw`
function $(sel, root) { return (root || document).querySelector(sel); }
function $all(sel, root) { return Array.prototype.slice.call((root || document).querySelectorAll(sel)); }

/* ---------- Profile avatars (web portal and admin) ---------- */
// Source of truth: Sources/Models/Profile.swift + ProfileAvatarView.swift
var AVATAR_COLORS = [
  { id: 'red', hex: '#E63338' }, { id: 'orange', hex: '#FA8C26' }, { id: 'yellow', hex: '#F7C733' },
  { id: 'green', hex: '#40C273' }, { id: 'teal', hex: '#2EB2BD' }, { id: 'blue', hex: '#4085F2' },
  { id: 'purple', hex: '#9461EB' }, { id: 'pink', hex: '#F2619E' }
];
var AVATAR_SYMBOLS = {
  'face.smiling': '<circle cx="12" cy="12" r="9" fill="none" stroke="currentColor" stroke-width="1.8"/><circle cx="9" cy="10" r="1.15" fill="currentColor"/><circle cx="15" cy="10" r="1.15" fill="currentColor"/><path d="M8.2 14.2c1.3 1.7 2.9 2.4 3.8 2.4s2.5-.7 3.8-2.4" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round"/>',
  'star.fill': '<path fill="currentColor" d="M12 3.1l2.35 4.76 5.25.76-3.8 3.7.9 5.24L12 15.1l-4.7 2.46.9-5.24-3.8-3.7 5.25-.76z"/>',
  'gamecontroller.fill': '<path fill="currentColor" d="M8.2 8.2h7.6c2.4 0 4.2 2.1 3.8 4.5l-.5 2.8c-.3 1.7-1.8 2.9-3.5 2.9h-7.2c-1.7 0-3.2-1.2-3.5-2.9l-.5-2.8c-.4-2.4 1.4-4.5 3.8-4.5zm1.3 2.2v1.4H8.1v1.6h1.4V15h1.6v-1.6h1.4v-1.6h-1.4v-1.4H9.5zm6.2 1.1a1.05 1.05 0 110 2.1 1.05 1.05 0 010-2.1zm1.9 1.9a1.05 1.05 0 110 2.1 1.05 1.05 0 010-2.1z"/>',
  'popcorn.fill': '<path fill="currentColor" d="M7.2 10.2h9.6l-.7 8.1c-.1.9-.9 1.6-1.8 1.6H9.7c-.9 0-1.7-.7-1.8-1.6l-.7-8.1zm1.6-5.2.6 1.8 1.2-.9.5 1.6 1.1-.7.6 1.5 1.1-.5.4 1.4h-7l.4-1.4 1.1.5.6-1.5 1.1.7.5-1.6 1.2.9z"/>',
  'moon.stars.fill': '<path fill="currentColor" d="M14.8 3.5a7.5 7.5 0 1 0 5.7 10.2 6.1 6.1 0 0 1-5.7-10.2zM18.1 5l.55 1.2 1.2.55-1.2.55L18.1 8.5l-.55-1.2-1.2-.55 1.2-.55z"/>',
  'bolt.fill': '<path fill="currentColor" d="M13.2 2.5L6.8 13.1h4.1l-.9 8.4 7.2-11.4h-4.3z"/>',
  'heart.fill': '<path fill="currentColor" d="M12 20.2s-7.2-4.4-9.1-8.3C1.4 9 2.6 6.2 5.3 5.5c1.7-.4 3.3.3 4.2 1.6.9-1.3 2.5-2 4.2-1.6 2.7.7 3.9 3.5 2.4 6.4-1.9 3.9-9.1 8.3-9.1 8.3z"/>',
  'pawprint.fill': '<path fill="currentColor" d="M8.1 9.1a1.7 1.7 0 112.3-2.5 1.7 1.7 0 01-2.3 2.5zm5.5 0a1.7 1.7 0 112.3-2.5 1.7 1.7 0 01-2.3 2.5zM6.2 12.4a1.55 1.55 0 112.1-2.2 1.55 1.55 0 01-2.1 2.2zm9.5 0a1.55 1.55 0 112.1-2.2 1.55 1.55 0 01-2.1 2.2zM12 13.2c-2.4 0-4.2 1.9-3.7 3.6.4 1.3 1.9 2.2 3.7 2.2s3.3-.9 3.7-2.2c.5-1.7-1.3-3.6-3.7-3.6z"/>',
  'flame.fill': '<path fill="currentColor" d="M12.2 2.8c.2 2.1 1.4 3.3 2.6 4.5 1.4 1.4 2.7 2.8 2.7 5.1 0 3.2-2.4 5.8-5.5 5.8S6.5 15.6 6.5 12.4c0-1.7.7-3.1 1.7-4.3.5 1.6 1.5 2.4 2.5 2.4-.2-1.8.4-3.5 1.5-5.7z"/>',
  'leaf.fill': '<path fill="currentColor" d="M19.2 4.8c-4.8-.4-9.3 1.2-11.6 5.1-1.5 2.5-1.6 5.4-.4 7.7l-2 2.1 1.3 1.2 2-2.1c2.3 1 5.1.7 7.4-.9 3.7-2.6 5.1-7.3 3.3-13.1z"/>'
};
var SYMBOL_IDS = Object.keys(AVATAR_SYMBOLS);
function colorHex(id) { var hit = AVATAR_COLORS.find(function (c) { return c.id === id; }); return hit ? hit.hex : '#4085F2'; }
function parseAvatar(profile) {
  var avatar = {};
  try { avatar = typeof profile.avatar_json === 'string' ? JSON.parse(profile.avatar_json) : (profile.avatar || {}); } catch (_) {}
  return {
    color: AVATAR_COLORS.some(function (c) { return c.id === avatar.color; }) ? avatar.color : 'blue',
    symbol: AVATAR_SYMBOLS[avatar.symbol] ? avatar.symbol : 'face.smiling'
  };
}
// Offsets that put each symbol's bounding box at the centre of the 24x24 viewBox (measured with getBBox).
var AVATAR_OFFSETS = {
  'star.fill': [0, 1.67], 'gamecontroller.fill': [0, -1.3], 'popcorn.fill': [0, -0.45], 'moon.stars.fill': [-1.27, 1.11],
  'heart.fill': [2.5, -0.79], 'pawprint.fill': [0.22, -0.55], 'flame.fill': [0, 1.5], 'leaf.fill': [-0.59, -0.82]
};
function avatarHtml(avatar, extraClass) {
  var o = AVATAR_OFFSETS[avatar.symbol] || [0, 0];
  return '<span class="avatar ' + (extraClass || '') + '" style="background:' + colorHex(avatar.color) + '"><svg viewBox="0 0 24 24" aria-hidden="true"><g transform="translate(' + o[0] + ' ' + o[1] + ')">' + AVATAR_SYMBOLS[avatar.symbol] + '</g></svg></span>';
}

function esc(value) {
  return String(value == null ? '' : value)
    .replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;').replace(/'/g, '&#39;');
}

function icon(name) {
  return '<svg class="icon" viewBox="0 0 24 24" aria-hidden="true">' + (ICONS[name] || '') + '</svg>';
}

var toastTimer = null;
function toast(message, tone) {
  var el = $('#toast');
  el.dataset.tone = tone || 'normal';
  el.innerHTML = (tone === 'success' ? icon('check') : '') + '<span>' + esc(message) + '</span>';
  // Re-showing the popover lifts it into the top layer, above any open modal dialog.
  if (el.showPopover) { if (el.matches(':popover-open')) el.hidePopover(); el.showPopover(); }
  el.classList.add('is-visible');
  clearTimeout(toastTimer);
  // Long messages explain something: leave time to read them.
  toastTimer = setTimeout(function () { el.classList.remove('is-visible'); }, Math.max(3200, message.length * 60));
}

/** JSON fetch that never throws: resolves { ok, status, data }. */
function api(path, options) {
  options = options || {};
  var headers = Object.assign({ 'Content-Type': 'application/json' }, options.headers || {});
  if (options.token) headers.Authorization = 'Bearer ' + options.token;
  return fetch(path, {
    method: options.method || (options.body ? 'POST' : 'GET'),
    headers: headers,
    body: options.body ? JSON.stringify(options.body) : undefined
  }).then(function (res) {
    return res.json().catch(function () { return {}; }).then(function (data) {
      return { ok: res.ok, status: res.status, data: data };
    });
  }).catch(function () {
    return { ok: false, status: 0, data: { error: 'Connexion impossible. Vérifiez votre réseau.' } };
  });
}

/** Swaps a button's label for a spinner while work runs, and restores it after. */
function withBusy(button, work) {
  if (!button) return work();
  var label = button.innerHTML;
  button.disabled = true;
  button.innerHTML = '<span class="spinner" aria-hidden="true"></span><span class="sr-only">Chargement</span>';
  return Promise.resolve().then(work).finally(function () {
    button.disabled = false;
    button.innerHTML = label;
  });
}

function closeDialog(dialog) { if (dialog && dialog.open) dialog.close(); }

document.addEventListener('click', function (event) {
  var closer = event.target.closest('[data-close]');
  if (closer) closeDialog(closer.closest('dialog'));
  // A click on the backdrop lands on the dialog element itself.
  if (event.target.tagName === 'DIALOG') closeDialog(event.target);

  var toggle = event.target.closest('[data-menu-toggle]');
  if (toggle) {
    var menu = toggle.closest('.menu');
    var open = menu && menu.classList.contains('is-open');
    closeMenus();
    if (menu && !open) openMenu(menu);
    return;
  }
  if (!event.target.closest('.menu')) closeMenus();
});

document.addEventListener('keydown', function (event) {
  if (event.key === 'Escape') closeMenus();
});

function openMenu(menu) {
  var pop = menu.querySelector('.menu-pop');
  var toggle = menu.querySelector('[data-menu-toggle]');
  if (!pop || !toggle) return;
  pop.hidden = false;
  pop.removeAttribute('aria-hidden');
  // Double rAF so the closed styles paint before .is-open transitions in.
  requestAnimationFrame(function () {
    requestAnimationFrame(function () {
      menu.classList.add('is-open');
      toggle.setAttribute('aria-expanded', 'true');
    });
  });
}

function closeMenus() {
  $all('.menu.is-open').forEach(function (menu) {
    var pop = menu.querySelector('.menu-pop');
    var toggle = menu.querySelector('[data-menu-toggle]');
    menu.classList.remove('is-open');
    if (toggle) toggle.setAttribute('aria-expanded', 'false');
    if (!pop) return;
    pop.setAttribute('aria-hidden', 'true');
    var done = false;
    var finish = function () {
      if (done || menu.classList.contains('is-open')) return;
      done = true;
      pop.hidden = true;
    };
    pop.addEventListener('transitionend', finish, { once: true });
    setTimeout(finish, 180);
  });
}

/**
 * Asks before a destructive action. With requireText, the confirm button stays
 * disabled until that exact text is typed.
 */
function confirmAction(options) {
  var dialog = $('#confirm-dialog');
  $('#confirm-title').textContent = options.title;
  $('#confirm-body').textContent = options.body || '';
  var input = $('#confirm-input');
  var field = $('#confirm-field');
  var ok = $('#confirm-ok');
  ok.textContent = options.confirmLabel || 'Confirmer';
  ok.className = 'btn ' + (options.danger ? 'btn-danger' : 'btn-primary');
  var asking = options.value !== undefined;
  field.hidden = !options.requireText && !asking;
  input.value = asking ? options.value : '';
  input.maxLength = options.maxLength || 524288;
  input.type = options.inputType || 'text';
  $('#confirm-hint').textContent = options.requireText ? 'Saisissez « ' + options.requireText + ' » pour confirmer' : (options.hint || '');
  var valid = function () { var text = input.value.trim(); return options.requireText ? text === options.requireText : !asking || (text && text !== options.value); };
  ok.disabled = !valid();
  input.oninput = function () { ok.disabled = !valid(); };
  input.onkeydown = function (e) { if (e.key === 'Enter' && !ok.disabled) { e.preventDefault(); ok.click(); } };
  return new Promise(function (resolve) {
    var confirmed = false;
    ok.onclick = function () { confirmed = true; dialog.close(); };
    dialog.addEventListener('close', function () { resolve(confirmed && asking ? input.value.trim() : confirmed); }, { once: true });
    dialog.showModal();
    if (options.requireText || asking) { input.focus(); input.select(); } else ok.focus();
  });
}

function relativeTime(ms) {
  if (!ms) return 'jamais';
  var minutes = Math.round((Date.now() - ms) / 60000);
  if (minutes < 2) return "à l'instant";
  if (minutes < 60) return 'il y a ' + minutes + ' min';
  var hours = Math.round(minutes / 60);
  if (hours < 24) return 'il y a ' + hours + ' h';
  var days = Math.round(hours / 24);
  if (days < 30) return 'il y a ' + days + ' j';
  return new Date(ms).toLocaleDateString('fr-FR', { day: 'numeric', month: 'short', year: 'numeric' });
}

function planBadge(plan) {
  var label = { free: 'Free', pro: 'Pro', ultra: 'Ultra' }[plan] || 'Free';
  return '<span class="badge badge-' + esc(plan || 'free') + '">' + label + '</span>';
}

function meter(label, used, max) {
  var ratio = max > 0 ? Math.min(1, used / max) : 0;
  return '<div><div class="meter-label"><span>' + esc(label) + '</span><span class="num">' + used + ' / ' + max + '</span></div>' +
    '<div class="meter-track" role="progressbar" aria-label="' + esc(label) + '" aria-valuemin="0" aria-valuemax="' + max + '" aria-valuenow="' + used + '">' +
    '<div class="meter-fill" style="scale: ' + ratio + ' 1"></div></div></div>';
}
`;

const sharedMarkup = `
<div id="toast" class="toast" role="status" aria-live="polite" popover="manual"></div>
<dialog id="confirm-dialog" class="sheet" aria-labelledby="confirm-title">
  <div class="sheet-head"><h2 id="confirm-title" class="title-md"></h2></div>
  <div class="sheet-body">
    <p id="confirm-body" class="muted"></p>
    <label id="confirm-field" class="field" hidden><span id="confirm-hint"></span><input id="confirm-input" autocomplete="off" spellcheck="false"></label>
  </div>
  <div class="sheet-foot"><button class="btn btn-quiet" data-close>Annuler</button><button id="confirm-ok" class="btn"></button></div>
</dialog>`;

/** Wraps a page body in the shared document, tokens and runtime. */
export function renderPage(options: { title: string; styles?: string; body: string; script: string }): string {
  return `<!DOCTYPE html>
<html lang="fr">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<meta name="theme-color" content="#141414">
<meta name="robots" content="noindex">
${faviconLink}
<title>${options.title}</title>
<style>${styles}${options.styles || ''}</style>
</head>
<body>
${options.body}
${sharedMarkup}
<script>
var ICONS = ${JSON.stringify(ICONS)};
${runtime}
${options.script}
</script>
</body>
</html>`;
}
