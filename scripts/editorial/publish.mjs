#!/usr/bin/env node
// Signs and publishes Plaid's editorial notices (ADR 0076). The private key never leaves this Mac: it lives in the
// login Keychain, the signature is made here, and the server and the apps only hold the public key. A compromised
// Worker, database or admin page therefore cannot publish anything the apps accept.
//
//   node scripts/editorial/publish.mjs keygen             once: key into the Keychain, prints the public key to pin
//   node scripts/editorial/publish.mjs check feed.json    validates and signs without sending (prints the envelope)
//   PLAID_ADMIN_PASSWORD=… node scripts/editorial/publish.mjs publish feed.json
//   node scripts/editorial/publish.mjs show               fetches the live feed and verifies it
//
// feed.json: { "notices": [ { "id", "titleID": "tmdb:123", "type": "movie"|"series", "day": "2026-12-16",
//   "hour": 9-21, "title", "body", "audience": "everyone"|"followers" } ] }. An empty list withdraws everything.
import { createPrivateKey, createPublicKey, generateKeyPairSync, sign, verify } from 'node:crypto';
import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';

const SERVICE = 'plaid-editorial-signing';
const API = process.env.PLAID_API || 'https://plaid-tv.pages.dev';
// The rules the apps enforce (EditorialFeed.swift) and the Worker checks (backend/src/editorial.ts): kept here so a
// mistake shows before signing, not as a notice the apps silently drop.
const LIMITS = { notices: 20, title: 60, body: 160, firstHour: 9, lastHour: 21 };
const LINK = /:\/\/|www\.|\b[a-z0-9-]+\.(com|fr|net|org|io|app|ly|co|me|tv|gg|xyz)\b/i;

function keychainKey() {
  try {
    return execFileSync('security', ['find-generic-password', '-a', 'plaid', '-s', SERVICE, '-w'], { encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] }).trim();
  } catch {
    throw new Error(`No signing key in the Keychain (${SERVICE}). Run: node scripts/editorial/publish.mjs keygen`);
  }
}

function rawPublicKey(publicKey) {
  // An Ed25519 SPKI is a 12-byte header and the 32-byte key.
  return publicKey.export({ format: 'der', type: 'spki' }).subarray(12).toString('base64');
}

function keygen() {
  try { keychainKey(); throw new Error('A signing key already exists: delete it in Keychain Access first.'); } catch (e) { if (!String(e.message).startsWith('No signing key')) throw e; }
  const { privateKey, publicKey } = generateKeyPairSync('ed25519');
  const secret = privateKey.export({ format: 'der', type: 'pkcs8' }).toString('base64');
  // `security -i` reads the command on stdin: the key never appears in a process list.
  execFileSync('security', ['-i'], { input: `add-generic-password -a plaid -s ${SERVICE} -l "Plaid editorial signing key" -w ${secret}\n` });
  console.log(`Public key (pin it in EditorialFeed.swift and backend/src/editorial.ts):\n${rawPublicKey(publicKey)}`);
}

function validate(notices) {
  if (!Array.isArray(notices) || notices.length > LIMITS.notices) throw new Error(`notices: a list of at most ${LIMITS.notices}`);
  const ids = new Set();
  for (const n of notices) {
    const where = `notice ${n?.id ?? '?'}`;
    if (!/^[a-z0-9-]{1,40}$/.test(n.id) || ids.has(n.id)) throw new Error(`${where}: id must be unique, a-z 0-9 - only`);
    ids.add(n.id);
    if (!/^tmdb:\d{1,9}$/.test(n.titleID)) throw new Error(`${where}: titleID like tmdb:123`);
    if (!['movie', 'series'].includes(n.type)) throw new Error(`${where}: type movie or series`);
    if (!/^\d{4}-\d{2}-\d{2}$/.test(n.day)) throw new Error(`${where}: day like 2026-12-16`);
    if (!Number.isInteger(n.hour) || n.hour < LIMITS.firstHour || n.hour > LIMITS.lastHour) throw new Error(`${where}: hour ${LIMITS.firstHour}-${LIMITS.lastHour}`);
    for (const [field, max] of [['title', LIMITS.title], ['body', LIMITS.body]]) {
      const text = n[field];
      if (typeof text !== 'string' || !text.trim() || [...text].length > max) throw new Error(`${where}: ${field} 1-${max} characters`);
      if (LINK.test(text)) throw new Error(`${where}: ${field} must not carry a link or an address`);
    }
    if (!['everyone', 'followers'].includes(n.audience)) throw new Error(`${where}: audience everyone or followers`);
  }
}

function envelopeFor(file) {
  const { notices } = JSON.parse(readFileSync(file, 'utf8'));
  validate(notices);
  const payload = Buffer.from(JSON.stringify({ version: 1, issuedAt: Date.now(), notices }), 'utf8');
  const key = createPrivateKey({ key: Buffer.from(keychainKey(), 'base64'), format: 'der', type: 'pkcs8' });
  const signature = sign(null, payload, key);
  if (!verify(null, payload, createPublicKey(key), signature)) throw new Error('signature does not verify');
  return { payload: payload.toString('base64'), signature: signature.toString('base64'), publicKey: rawPublicKey(createPublicKey(key)) };
}

async function publish(file) {
  const password = process.env.PLAID_ADMIN_PASSWORD;
  if (!password) throw new Error('Set PLAID_ADMIN_PASSWORD');
  const { payload, signature } = envelopeFor(file);
  const login = await fetch(`${API}/api/admin/login`, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ password }) });
  const { token, error } = await login.json();
  if (!token) throw new Error(`admin login: ${error ?? login.status}`);
  const sent = await fetch(`${API}/api/admin/editorial`, {
    method: 'POST', headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${token}` },
    body: JSON.stringify({ payload, signature }),
  });
  console.log(sent.status, JSON.stringify(await sent.json(), null, 2));
  if (!sent.ok) process.exitCode = 1;
}

async function show() {
  const response = await fetch(`${API}/api/editorial`, { cache: 'no-store' });
  if (response.status === 204) return console.log('No feed published.');
  const { payload, signature } = await response.json();
  const key = createPublicKey({ key: Buffer.concat([Buffer.from('302a300506032b6570032100', 'hex'), Buffer.from(keychainPublic(), 'base64')]), format: 'der', type: 'spki' });
  const ok = verify(null, Buffer.from(payload, 'base64'), key, Buffer.from(signature, 'base64'));
  console.log(ok ? 'Signature OK' : 'SIGNATURE INVALID', JSON.stringify(JSON.parse(Buffer.from(payload, 'base64')), null, 2));
}

function keychainPublic() {
  return rawPublicKey(createPublicKey(createPrivateKey({ key: Buffer.from(keychainKey(), 'base64'), format: 'der', type: 'pkcs8' })));
}

const [command, file] = process.argv.slice(2);
try {
  if (command === 'keygen') keygen();
  else if (command === 'check' && file) console.log(JSON.stringify(envelopeFor(file), null, 2));
  else if (command === 'publish' && file) await publish(file);
  else if (command === 'show') await show();
  else console.log('Usage: keygen | check <feed.json> | publish <feed.json> | show');
} catch (error) {
  console.error(error.message);
  process.exitCode = 1;
}
