#!/usr/bin/env node
// Walks the App Review notes against the live service (guideline 2.1: the demo account must sign in and reach the
// change). Public checks always run; the sign-in check runs when PLAID_REVIEW_PASSWORD is set. The password is read
// from the environment only, never stored, and the session this opens is signed out again before exiting.
//
//   node scripts/check-review-account.mjs                                     public checks only
//   PLAID_REVIEW_PASSWORD=… node scripts/check-review-account.mjs             plus the sign-in
// Exit code 1 when a check fails, 2 when the sign-in was asked for and could not run.
const API = process.env.PLAID_API || 'https://plaid-tv.pages.dev';
const EMAIL = process.env.PLAID_REVIEW_EMAIL || 'review@plaid-tv.app';
const PASSWORD = process.env.PLAID_REVIEW_PASSWORD;
// The four Creative Commons films the demo extension serves (backend/src/demo-extension.ts).
const FILMS = { tt1254207: 'Big Buck Bunny', tt1727587: 'Sintel', tt2285752: 'Tears of Steel', tt0807840: 'Elephants Dream' };

let failures = 0;
const ok = (name, detail = '') => console.log(`ok    ${name}${detail ? ` · ${detail}` : ''}`);
const fail = (name, detail) => { failures += 1; console.log(`FAIL  ${name} · ${detail}`); };
const check = (name, passed, detail) => (passed ? ok(name) : fail(name, detail));

async function json(path, init) {
  const response = await fetch(`${API}${path}`, { ...init, signal: AbortSignal.timeout(20_000) });
  return { status: response.status, data: await response.json().catch(() => null) };
}

async function publicChecks() {
  const manifest = await json('/demo/manifest.json');
  check('demo extension manifest', manifest.status === 200 && manifest.data?.name === 'Plaid Démo', `status ${manifest.status}`);
  for (const [id, title] of Object.entries(FILMS)) {
    const { data } = await json(`/demo/stream/movie/${id}.json`);
    const url = data?.streams?.[0]?.url;
    if (!url) { fail(`${title}: stream`, 'the extension returned none'); continue; }
    // The film itself must still be where the extension says: a dead link is a reviewer who cannot play anything.
    const file = await fetch(url, { headers: { Range: 'bytes=0-0' }, redirect: 'follow', signal: AbortSignal.timeout(30_000) }).catch((e) => e);
    check(`${title}: file reachable`, file.status === 200 || file.status === 206, file.status ?? String(file));
  }
  const privacy = await fetch(`${API}/privacy/`, { signal: AbortSignal.timeout(20_000) });
  check('privacy policy page', privacy.status === 200, `status ${privacy.status}`);
  const support = await fetch(`${API}/support/`, { signal: AbortSignal.timeout(20_000) });
  check('support page', support.status === 200, `status ${support.status}`);
}

async function signInChecks() {
  const login = await json('/api/auth/login', {
    method: 'POST', headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ email: EMAIL, password: PASSWORD, deviceName: 'check-review-account', clientKind: 'browser' }),
  });
  if (login.status !== 200 || !login.data?.token) return fail('sign-in', `status ${login.status} ${login.data?.error ?? ''}`);
  ok('sign-in');
  const headers = { Authorization: `Bearer ${login.data.token}` };
  try {
    const account = await json('/api/account', { headers });
    check('account data', account.status === 200 && account.data?.email === EMAIL, `status ${account.status}`);
    const addons = account.data?.addons ?? [];
    check('Plaid Démo on the account', addons.some((url) => url.startsWith('https://plaid-tv.pages.dev/demo')), `addons: ${addons.length}`);
    check('demo films downloadable', (account.data?.downloadAllowlist ?? []).includes('https://plaid-tv.pages.dev/demo'), 'not on the allowlist');
    check('a profile exists', (account.data?.profiles ?? []).length > 0, 'no profile');
  } finally {
    // Leaves no device behind: the review account has a device limit like any other.
    await fetch(`${API}/api/auth/logout`, { method: 'POST', headers, signal: AbortSignal.timeout(20_000) }).catch(() => {});
  }
}

console.log(`${API} · ${EMAIL}`);
await publicChecks();
if (PASSWORD) await signInChecks();
else console.log('skip  sign-in · set PLAID_REVIEW_PASSWORD to check it');
if (failures) { console.log(`\n${failures} check(s) failed`); process.exit(1); }
if (!PASSWORD && process.argv.includes('--require-login')) process.exit(2);
console.log('\nall checks passed');
