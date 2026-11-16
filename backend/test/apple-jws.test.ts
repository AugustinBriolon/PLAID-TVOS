/**
 * StoreKit transaction verification (ADR 0030): the chain, the pinned root, the ES256 signature and the payload checks.
 * Needs the `openssl` CLI to build a real certificate chain.
 */

import { test, before } from 'node:test';
import assert from 'node:assert/strict';
import { verifyAppleTransaction, APPLE_ROOT_CA_G3_SHA256 } from '../src/apple-jws.ts';
import { createAppleTestChain, opensslAvailable, transaction, type AppleTestChain } from './apple-chain.ts';

const skip = opensslAvailable() ? false : 'openssl CLI not available';
let chain: AppleTestChain;
before(() => { if (!skip) chain = createAppleTestChain(); });

const verify = (jws: string, options: object = {}) => verifyAppleTransaction(jws, { rootSha256: chain.rootSha256, ...options });

test('a transaction signed through the trusted chain is accepted and decoded', { skip }, async () => {
  const payload = await verify(chain.sign(transaction({ productId: 'plaid.ultra.yearly' })));
  assert.equal(payload.productId, 'plaid.ultra.yearly');
  assert.equal(payload.originalTransactionId, '1000000000001');
});

test('the production trust anchor is Apple Root CA G3, not a test chain', { skip }, async () => {
  await assert.rejects(verifyAppleTransaction(chain.sign(transaction())), /untrusted root/);
  assert.match(APPLE_ROOT_CA_G3_SHA256, /^[0-9a-f]{64}$/);
});

test('a changed payload breaks the signature', { skip }, async () => {
  const [header, , signature] = chain.sign(transaction()).split('.');
  const forged = Buffer.from(JSON.stringify(transaction({ productId: 'plaid.ultra.lifetime' }))).toString('base64url');
  await assert.rejects(verify(`${header}.${forged}.${signature}`), /bad signature/);
});

test('an unsigned or hand-made JWS is refused', { skip }, async () => {
  const fake = (header: object) => `${Buffer.from(JSON.stringify(header)).toString('base64url')}.${Buffer.from(JSON.stringify(transaction())).toString('base64url')}.sig`;
  await assert.rejects(verify(fake({ alg: 'none' })), /unexpected algorithm/);
  await assert.rejects(verify(fake({ alg: 'ES256' })), /unexpected certificate chain/);
  await assert.rejects(verify('e30.e30.sig'), /unexpected algorithm/);
  await assert.rejects(verify('garbage'), /not a JWS/);
});

test('a signature by a chain that does not end at the pinned root is refused', { skip }, async () => {
  const other = createAppleTestChain();
  await assert.rejects(verify(other.sign(transaction())), /untrusted root/);
});

test('a leaf not issued by the intermediate is refused', { skip }, async () => {
  const other = createAppleTestChain();
  const swapped = [other.x5c[0], chain.x5c[1], chain.x5c[2]];
  await assert.rejects(verify(chain.sign(transaction(), { x5c: swapped })), /broken chain/);
});

test('certificates without Apple\'s App Store markers are refused', { skip }, async () => {
  const noLeafMarker = createAppleTestChain({ leafOid: false });
  await assert.rejects(verifyAppleTransaction(noLeafMarker.sign(transaction()), { rootSha256: noLeafMarker.rootSha256 }), /not an App Store certificate/);
  const noIntermediateMarker = createAppleTestChain({ intermediateOid: false });
  await assert.rejects(verifyAppleTransaction(noIntermediateMarker.sign(transaction()), { rootSha256: noIntermediateMarker.rootSha256 }), /not an App Store certificate/);
});

test('a transaction for another app, or from local Xcode testing, is refused', { skip }, async () => {
  await assert.rejects(verify(chain.sign(transaction({ bundleId: 'com.example.other' }))), /wrong bundle/);
  await assert.rejects(verify(chain.sign(transaction({ environment: 'Xcode' }))), /environment Xcode/);
  assert.equal((await verify(chain.sign(transaction({ environment: 'Production' })))).environment, 'Production');
});

test('certificates must have been valid when Apple signed, and the signature cannot be dated in the future', { skip }, async () => {
  await assert.rejects(verify(chain.sign(transaction({ signedDate: Date.UTC(2001, 0, 1) }))), /not valid at signing time/);
  await assert.rejects(verify(chain.sign(transaction({ signedDate: Date.now() + 3 * 86_400_000 }))), /signed in the future/);
});
