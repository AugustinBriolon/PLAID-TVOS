/**
 * A throwaway certificate chain shaped like Apple's StoreKit one (P-384 root and intermediate, P-256 leaf,
 * ecdsa-with-SHA384, Apple's marker OIDs), built with the `openssl` CLI. Signs real ES256 JWS for the tests.
 */

import { execFileSync } from 'node:child_process';
import { createHash, createPrivateKey, sign, X509Certificate } from 'node:crypto';
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

export const BUNDLE_ID = 'com.h6245.plaid';

export function opensslAvailable(): boolean {
  try {
    execFileSync('openssl', ['version'], { stdio: 'ignore' });
    return true;
  } catch {
    return false;
  }
}

const b64url = (data: string | Buffer) => Buffer.from(data).toString('base64url');

export interface AppleTestChain {
  /** SHA-256 (hex) of the root: what `APPLE_ROOT_CA_SHA256` is set to in tests. */
  rootSha256: string;
  x5c: string[];
  /** Signs `payload` with the leaf key; `x5c` and `alg` can be overridden to forge variants. */
  sign(payload: object, overrides?: { x5c?: string[]; alg?: string }): string;
}

export function createAppleTestChain(options: { leafOid?: boolean; intermediateOid?: boolean } = {}): AppleTestChain {
  const dir = mkdtempSync(join(tmpdir(), 'plaid-apple-chain-'));
  const run = (...args: string[]) => execFileSync('openssl', args, { cwd: dir, stdio: 'pipe' });
  try {
    const config = (name: string, body: string) => writeFileSync(join(dir, name), `[ext]\n${body}\n`);
    config('root.cnf', 'basicConstraints=critical,CA:TRUE');
    config('intermediate.cnf', `basicConstraints=critical,CA:TRUE${options.intermediateOid === false ? '' : '\n1.2.840.113635.100.6.2.1=ASN1:NULL'}`);
    config('leaf.cnf', `basicConstraints=critical,CA:FALSE${options.leafOid === false ? '' : '\n1.2.840.113635.100.6.11.1=ASN1:NULL'}`);

    run('ecparam', '-name', 'secp384r1', '-genkey', '-noout', '-out', 'root.key');
    run('req', '-new', '-x509', '-key', 'root.key', '-sha384', '-days', '3650', '-subj', '/CN=Test Root', '-out', 'root.pem', '-extensions', 'ext', '-config', 'root.cnf');
    run('ecparam', '-name', 'secp384r1', '-genkey', '-noout', '-out', 'intermediate.key');
    run('req', '-new', '-key', 'intermediate.key', '-subj', '/CN=Test Intermediate', '-out', 'intermediate.csr');
    run('x509', '-req', '-in', 'intermediate.csr', '-CA', 'root.pem', '-CAkey', 'root.key', '-CAcreateserial', '-sha384', '-days', '3650', '-extfile', 'intermediate.cnf', '-extensions', 'ext', '-out', 'intermediate.pem');
    run('ecparam', '-name', 'prime256v1', '-genkey', '-noout', '-out', 'leaf.key');
    run('req', '-new', '-key', 'leaf.key', '-subj', '/CN=Test Leaf', '-out', 'leaf.csr');
    run('x509', '-req', '-in', 'leaf.csr', '-CA', 'intermediate.pem', '-CAkey', 'intermediate.key', '-CAcreateserial', '-sha384', '-days', '3650', '-extfile', 'leaf.cnf', '-extensions', 'ext', '-out', 'leaf.pem');

    const der = (name: string) => new X509Certificate(readFileSync(join(dir, name))).raw;
    const x5c = ['leaf.pem', 'intermediate.pem', 'root.pem'].map((name) => der(name).toString('base64'));
    const leafKey = createPrivateKey(readFileSync(join(dir, 'leaf.key')));
    return {
      rootSha256: createHash('sha256').update(der('root.pem')).digest('hex'),
      x5c,
      sign(payload, overrides = {}) {
        const header = b64url(JSON.stringify({ alg: overrides.alg ?? 'ES256', x5c: overrides.x5c ?? x5c }));
        const body = b64url(JSON.stringify(payload));
        const signature = sign('sha256', Buffer.from(`${header}.${body}`), { key: leafKey, dsaEncoding: 'ieee-p1363' });
        return `${header}.${body}.${signature.toString('base64url')}`;
      },
    };
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
}

/** A StoreKit transaction payload as Apple signs it. */
export function transaction(overrides: Record<string, unknown> = {}) {
  return {
    transactionId: '2000000000001',
    originalTransactionId: '1000000000001',
    bundleId: BUNDLE_ID,
    productId: 'plaid.pro.monthly',
    environment: 'Sandbox',
    signedDate: Date.now(),
    expiresDate: Date.now() + 30 * 86_400_000,
    ...overrides,
  };
}
