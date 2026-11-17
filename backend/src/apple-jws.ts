/**
 * Verifies a StoreKit 2 signed transaction (JWS) the way Apple documents it (ADR 0030):
 * the `x5c` header carries leaf → intermediate → root; the root is pinned by SHA-256, each certificate is signed by
 * the next one and carries Apple's App Store marker OIDs, and the ES256 signature is checked with the leaf key.
 * WebCrypto only (no SDK, no network): the certificates are parsed by the small DER reader below.
 */

/** SHA-256 of "Apple Root CA - G3" (DER), https://www.apple.com/certificateauthority/. */
export const APPLE_ROOT_CA_G3_SHA256 = '63343abfb89a6a03ebb57e9b3f5fa7be7c4f5c756f3017b3a8c488c3653e9179';
/** Bundle identifier of the Plaid app (`project.yml`). */
export const APPLE_BUNDLE_ID = 'com.h6245.plaid';
/** `Sandbox` covers TestFlight and App Review; `Xcode` (local StoreKit testing) is signed by a local CA and never accepted. */
const ACCEPTED_ENVIRONMENTS = new Set(['Production', 'Sandbox']);
const INTERMEDIATE_OID = '1.2.840.113635.100.6.2.1';
const RECEIPT_LEAF_OID = '1.2.840.113635.100.6.11.1';
const CLOCK_SKEW_MS = 24 * 60 * 60 * 1000;

const SIGNATURE_HASH: Record<string, 'SHA-256' | 'SHA-384'> = {
  '1.2.840.10045.4.3.2': 'SHA-256',
  '1.2.840.10045.4.3.3': 'SHA-384',
};
const CURVES: Record<string, { name: 'P-256' | 'P-384'; size: number }> = {
  '1.2.840.10045.3.1.7': { name: 'P-256', size: 32 },
  '1.3.132.0.34': { name: 'P-384', size: 48 },
};

interface Tlv { tag: number; start: number; contentStart: number; end: number }

function readTlv(bytes: Uint8Array, offset: number, limit = bytes.length): Tlv {
  if (offset + 2 > limit) throw new Error('der truncated');
  let length = bytes[offset + 1];
  let contentStart = offset + 2;
  if (length & 0x80) {
    const count = length & 0x7f;
    if (count === 0 || count > 4 || contentStart + count > limit) throw new Error('der length');
    length = 0;
    for (let i = 0; i < count; i++) length = length * 256 + bytes[contentStart + i];
    contentStart += count;
  }
  if (contentStart + length > limit) throw new Error('der truncated');
  return { tag: bytes[offset], start: offset, contentStart, end: contentStart + length };
}

function children(bytes: Uint8Array, parent: Tlv): Tlv[] {
  const out: Tlv[] = [];
  for (let p = parent.contentStart; p < parent.end;) {
    const child = readTlv(bytes, p, parent.end);
    out.push(child);
    p = child.end;
  }
  return out;
}

function oid(bytes: Uint8Array, tlv: Tlv): string {
  const body = bytes.subarray(tlv.contentStart, tlv.end);
  const parts = [Math.floor(body[0] / 40), body[0] % 40];
  let value = 0;
  for (let i = 1; i < body.length; i++) {
    value = value * 128 + (body[i] & 0x7f);
    if (!(body[i] & 0x80)) { parts.push(value); value = 0; }
  }
  return parts.join('.');
}

/** UTCTime (0x17) or GeneralizedTime (0x18) to epoch milliseconds. */
function time(bytes: Uint8Array, tlv: Tlv): number {
  const text = new TextDecoder().decode(bytes.subarray(tlv.contentStart, tlv.end));
  const match = (tlv.tag === 0x17 ? /^(\d{2})(\d{10})Z$/ : /^(\d{4})(\d{10})Z$/).exec(text);
  if (!match) throw new Error('der time');
  const year = tlv.tag === 0x17 ? Number(match[1]) + (Number(match[1]) >= 50 ? 1900 : 2000) : Number(match[1]);
  const [month, day, hour, minute, second] = [2, 4, 6, 8, 10].map((i) => Number(match[2].slice(i - 2, i)));
  return Date.UTC(year, month - 1, day, hour, minute, second);
}

export interface Certificate {
  der: Uint8Array;
  tbs: Uint8Array;
  signatureAlgorithm: string;
  signature: Uint8Array;
  issuer: Uint8Array;
  subject: Uint8Array;
  spki: Uint8Array;
  curve: { name: 'P-256' | 'P-384'; size: number };
  notBefore: number;
  notAfter: number;
  extensionOids: string[];
}

export function parseCertificate(der: Uint8Array): Certificate {
  const certificate = readTlv(der, 0);
  if (certificate.tag !== 0x30 || certificate.end !== der.length) throw new Error('certificate shape');
  const [tbs, algorithm, signature] = children(der, certificate);
  const fields = children(der, tbs);
  const i = fields[0].tag === 0xa0 ? 1 : 0; // optional [0] version, then serial, algorithm
  const [notBefore, notAfter] = children(der, fields[i + 3]);
  const keyInfo = children(der, fields[i + 5]);
  const [keyType, keyParameters] = children(der, keyInfo[0]);
  if (oid(der, keyType) !== '1.2.840.10045.2.1') throw new Error('unsupported key type');
  const curve = CURVES[oid(der, keyParameters)];
  if (!curve) throw new Error('unsupported curve');
  const extensions = fields.find((f) => f.tag === 0xa3);
  const extensionOids = extensions
    ? children(der, children(der, extensions)[0]).map((e) => oid(der, children(der, e)[0]))
    : [];
  return {
    der,
    tbs: der.subarray(tbs.start, tbs.end),
    signatureAlgorithm: oid(der, children(der, algorithm)[0]),
    signature: der.subarray(signature.contentStart + 1, signature.end), // skip the unused-bits byte
    issuer: der.subarray(fields[i + 2].start, fields[i + 2].end),
    subject: der.subarray(fields[i + 4].start, fields[i + 4].end),
    spki: der.subarray(fields[i + 5].start, fields[i + 5].end),
    curve,
    notBefore: time(der, notBefore),
    notAfter: time(der, notAfter),
    extensionOids,
  };
}

/** X.509 carries ECDSA signatures as DER `SEQUENCE { r, s }`; WebCrypto wants fixed-width `r || s`. */
function derSignatureToRaw(der: Uint8Array, size: number): Uint8Array {
  const sequence = readTlv(der, 0);
  if (sequence.tag !== 0x30) throw new Error('signature shape');
  const raw = new Uint8Array(size * 2);
  children(der, sequence).slice(0, 2).forEach((integer, index) => {
    let value = der.subarray(integer.contentStart, integer.end);
    while (value.length > size && value[0] === 0) value = value.subarray(1);
    if (value.length > size) throw new Error('signature size');
    raw.set(value, index * size + size - value.length);
  });
  return raw;
}

function sameBytes(a: Uint8Array, b: Uint8Array): boolean {
  return a.length === b.length && a.every((byte, i) => byte === b[i]);
}

async function importKey(cert: Certificate): Promise<CryptoKey> {
  return crypto.subtle.importKey('spki', cert.spki, { name: 'ECDSA', namedCurve: cert.curve.name }, false, ['verify']);
}

export async function isSignedBy(child: Certificate, parent: Certificate): Promise<boolean> {
  const hash = SIGNATURE_HASH[child.signatureAlgorithm];
  if (!hash || !sameBytes(child.issuer, parent.subject)) return false;
  return crypto.subtle.verify(
    { name: 'ECDSA', hash }, await importKey(parent), derSignatureToRaw(child.signature, parent.curve.size), child.tbs
  );
}

function base64ToBytes(text: string): Uint8Array {
  const standard = text.replace(/-/g, '+').replace(/_/g, '/');
  return Uint8Array.from(atob(standard + '='.repeat((4 - (standard.length % 4)) % 4)), (c) => c.charCodeAt(0));
}

function decodeJson(part: string): any {
  return JSON.parse(new TextDecoder().decode(base64ToBytes(part)));
}

async function sha256Hex(bytes: Uint8Array): Promise<string> {
  return [...new Uint8Array(await crypto.subtle.digest('SHA-256', bytes))].map((b) => b.toString(16).padStart(2, '0')).join('');
}

export interface VerifyOptions {
  /** Test hook: SHA-256 (hex) of the trusted root; defaults to Apple Root CA - G3. */
  rootSha256?: string;
  bundleId?: string;
  nowMs?: number;
  /** Public launch switch: `Sandbox` (TestFlight, App Review) is then refused like `Xcode`. */
  rejectSandbox?: boolean;
}

/** Bundle and environment of a transaction, or of the `data` of a server notification. */
function checkApp(fields: any, options: VerifyOptions): void {
  if (fields?.bundleId !== (options.bundleId ?? APPLE_BUNDLE_ID)) throw new Error('wrong bundle');
  if (!ACCEPTED_ENVIRONMENTS.has(fields.environment) || (options.rejectSandbox && fields.environment !== 'Production')) {
    throw new Error(`environment ${fields.environment}`);
  }
}

/** Returns the transaction payload, or throws an Error whose message names the failed check. */
export async function verifyAppleTransaction(jws: string, options: VerifyOptions = {}): Promise<any> {
  const payload = await verifyAppleJws(jws, options);
  checkApp(payload, options);
  return payload;
}

/**
 * App Store Server Notification V2: the envelope and the transaction inside it are both signed by Apple.
 * Returns the notification type and the verified transaction (absent for a `TEST` notification).
 */
export async function verifyAppleNotification(signedPayload: string, options: VerifyOptions = {}): Promise<{ type: string; transaction: any | null }> {
  const envelope = await verifyAppleJws(signedPayload, options);
  checkApp(envelope.data, options);
  const inner = envelope.data.signedTransactionInfo;
  return { type: String(envelope.notificationType ?? ''), transaction: typeof inner === 'string' ? await verifyAppleTransaction(inner, options) : null };
}

/** Chain, pinned root, signature and dates of any JWS Apple's App Store signs. */
async function verifyAppleJws(jws: string, options: VerifyOptions): Promise<any> {
  const nowMs = options.nowMs ?? Date.now();
  const parts = jws.split('.');
  if (parts.length !== 3) throw new Error('not a JWS');
  const header = decodeJson(parts[0]);
  if (header.alg !== 'ES256') throw new Error('unexpected algorithm');
  if (!Array.isArray(header.x5c) || header.x5c.length !== 3 || !header.x5c.every((c: unknown) => typeof c === 'string')) {
    throw new Error('unexpected certificate chain');
  }

  const ders = header.x5c.map(base64ToBytes);
  if ((await sha256Hex(ders[2])) !== (options.rootSha256 ?? APPLE_ROOT_CA_G3_SHA256)) throw new Error('untrusted root');
  const [leaf, intermediate, root] = ders.map(parseCertificate);
  if (!(await isSignedBy(leaf, intermediate)) || !(await isSignedBy(intermediate, root))) throw new Error('broken chain');
  if (!leaf.extensionOids.includes(RECEIPT_LEAF_OID) || !intermediate.extensionOids.includes(INTERMEDIATE_OID)) {
    throw new Error('not an App Store certificate');
  }

  const signature = base64ToBytes(parts[2]);
  if (leaf.curve.name !== 'P-256' || signature.length !== 64) throw new Error('unexpected signature');
  const signed = new TextEncoder().encode(`${parts[0]}.${parts[1]}`);
  const valid = await crypto.subtle.verify({ name: 'ECDSA', hash: 'SHA-256' }, await importKey(leaf), signature, signed);
  if (!valid) throw new Error('bad signature');

  const payload = decodeJson(parts[1]);
  // The signed date is authenticated by the signature: certificates must have been valid when Apple signed.
  const signedAtMs = typeof payload.signedDate === 'number' ? payload.signedDate : nowMs;
  if (signedAtMs > nowMs + CLOCK_SKEW_MS) throw new Error('signed in the future');
  if ([leaf, intermediate, root].some((c) => signedAtMs < c.notBefore || signedAtMs > c.notAfter)) {
    throw new Error('certificate not valid at signing time');
  }
  return payload;
}
