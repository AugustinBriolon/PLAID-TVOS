/**
 * Web subscriptions with Stripe (ADR 0030): Checkout to buy, the customer portal to manage, and a signed
 * webhook that writes the `stripe` entitlement. Plain `fetch` + WebCrypto: no SDK in the Worker.
 * Stripe prices carry lookup keys equal to the Apple product ids (`plaid.pro.monthly`, …).
 */

import { json } from './shared.ts';
import type { Env } from './shared.ts';
import { getEntitlement, setEntitlement, recomputePlan, planForProductId, isActive } from './entitlements.ts';

const STRIPE_API = 'https://api.stripe.com/v1';
const SIGNATURE_TOLERANCE_S = 5 * 60;
/** Renewals land a little after the period ends: keep the plan open meanwhile. */
const RENEWAL_GRACE_MS = 24 * 60 * 60 * 1000;
const LIVE_STATUSES = new Set(['active', 'trialing', 'past_due']);

async function stripe(env: Env, method: 'GET' | 'POST' | 'DELETE', path: string, params?: Record<string, string>): Promise<any> {
  const body = params ? new URLSearchParams(params).toString() : undefined;
  const target = method === 'GET' && body ? `${STRIPE_API}${path}?${body}` : `${STRIPE_API}${path}`;
  const res = await fetch(target, {
    method,
    headers: {
      Authorization: `Bearer ${env.STRIPE_SECRET_KEY}`,
      ...(method === 'GET' ? {} : { 'Content-Type': 'application/x-www-form-urlencoded' }),
    },
    body: method === 'GET' ? undefined : body,
  });
  const data: any = await res.json().catch(() => ({}));
  if (!res.ok) throw new Error(`stripe ${method} ${path}: ${res.status} ${data?.error?.message || ''}`);
  return data;
}

function hex(bytes: ArrayBuffer): string {
  return [...new Uint8Array(bytes)].map((b) => b.toString(16).padStart(2, '0')).join('');
}

/** Stripe-Signature: `t=<unix>,v1=<hex hmac of "t.payload">[,v1=…]`. */
export async function verifyStripeSignature(payload: string, header: string, secret: string, nowMs = Date.now()): Promise<boolean> {
  const parts = header.split(',').map((p) => p.split('='));
  const timestamp = Number(parts.find(([k]) => k === 't')?.[1]);
  const signatures = parts.filter(([k]) => k === 'v1').map(([, v]) => v);
  if (!Number.isFinite(timestamp) || signatures.length === 0) return false;
  if (Math.abs(nowMs / 1000 - timestamp) > SIGNATURE_TOLERANCE_S) return false;
  const key = await crypto.subtle.importKey('raw', new TextEncoder().encode(secret), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
  const expected = hex(await crypto.subtle.sign('HMAC', key, new TextEncoder().encode(`${timestamp}.${payload}`)));
  return signatures.some((candidate) => {
    if (candidate.length !== expected.length) return false;
    let diff = 0;
    for (let i = 0; i < expected.length; i++) diff |= candidate.charCodeAt(i) ^ expected.charCodeAt(i);
    return diff === 0;
  });
}

/**
 * Stops billing before an account is deleted. Returns false when an active subscription could not be
 * cancelled: the caller must then keep the account, or the household would keep paying for nothing.
 */
export async function cancelStripeSubscription(env: Env, accountId: string): Promise<boolean> {
  const row = await getEntitlement(env, accountId, 'stripe');
  if (!row?.stripe_subscription_id || !isActive(row.expires_at_ms)) return true;
  if (!env.STRIPE_SECRET_KEY) return false;
  try {
    await stripe(env, 'DELETE', `/subscriptions/${encodeURIComponent(row.stripe_subscription_id)}`);
    return true;
  } catch (error) {
    console.error(JSON.stringify({ stripe: 'cancel_failed', accountId, error: String(error) }));
    return false;
  }
}

/** Billing facts the portal needs to show "S'abonner" or "Gérer l'abonnement". */
export async function stripeBillingState(env: Env, accountId: string): Promise<{ webCheckout: boolean; manageable: boolean; active: boolean }> {
  const row = await getEntitlement(env, accountId, 'stripe');
  return {
    webCheckout: Boolean(env.STRIPE_SECRET_KEY),
    manageable: Boolean(env.STRIPE_SECRET_KEY && row?.stripe_customer_id),
    active: Boolean(row && isActive(row.expires_at_ms)),
  };
}

async function createCheckout(request: Request, env: Env, url: URL, accountId: string): Promise<Response> {
  const { productId } = (await request.json().catch(() => ({}))) as any;
  const plan = typeof productId === 'string' ? planForProductId(productId) : null;
  if (!plan) return json({ error: 'Offre inconnue.' }, 400);
  const existing = await getEntitlement(env, accountId, 'stripe');
  if (existing && isActive(existing.expires_at_ms)) {
    return json({ error: 'Un abonnement web est déjà actif : changez-le depuis « Gérer l’abonnement ».', code: 'already_subscribed' }, 409);
  }
  const account: any = await env.DB.prepare('SELECT email FROM accounts WHERE id = ?').bind(accountId).first();
  const prices = await stripe(env, 'GET', '/prices', { 'lookup_keys[]': productId, active: 'true', limit: '1' });
  const price = prices?.data?.[0];
  if (!price?.id) return json({ error: 'Offre indisponible pour le moment.' }, 503);

  const lifetime = productId.endsWith('.lifetime');
  const params: Record<string, string> = {
    mode: lifetime ? 'payment' : 'subscription',
    'line_items[0][price]': price.id,
    'line_items[0][quantity]': '1',
    success_url: `${url.origin}/?billing=success#compte`,
    cancel_url: `${url.origin}/#compte`,
    client_reference_id: accountId,
    'metadata[account_id]': accountId,
    'metadata[product_id]': productId,
    locale: 'fr',
  };
  if (existing?.stripe_customer_id) params.customer = existing.stripe_customer_id;
  else if (account?.email) params.customer_email = account.email;
  if (lifetime) {
    if (!params.customer) params.customer_creation = 'always';
  } else {
    params['subscription_data[metadata][account_id]'] = accountId;
    params['subscription_data[metadata][product_id]'] = productId;
  }
  const session = await stripe(env, 'POST', '/checkout/sessions', params);
  return json({ url: session.url });
}

async function createPortal(env: Env, url: URL, accountId: string): Promise<Response> {
  const row = await getEntitlement(env, accountId, 'stripe');
  if (!row?.stripe_customer_id) return json({ error: 'Aucun abonnement web sur ce compte.' }, 404);
  const session = await stripe(env, 'POST', '/billing_portal/sessions', {
    customer: row.stripe_customer_id,
    return_url: `${url.origin}/#compte`,
  });
  return json({ url: session.url });
}

/** The account named by Stripe metadata, or null when it no longer exists (deleted after purchase). */
async function existingAccountId(env: Env, accountId: unknown): Promise<string | null> {
  if (typeof accountId !== 'string' || !accountId) return null;
  const row = await env.DB.prepare('SELECT id FROM accounts WHERE id = ?').bind(accountId).first();
  return row ? accountId : null;
}

async function applyLifetimePurchase(env: Env, session: any, eventMs: number): Promise<void> {
  if (session.mode !== 'payment' || session.payment_status !== 'paid') return;
  const accountId = await existingAccountId(env, session.metadata?.account_id || session.client_reference_id);
  const productId = session.metadata?.product_id || '';
  const plan = planForProductId(productId);
  if (!plan || !accountId) return;
  // shortcut: a refunded lifetime purchase is not withdrawn automatically (no charge.refunded handling); revoke it from the admin console until refunds happen often.
  await setEntitlement(env, accountId, {
    source: 'stripe', productId, plan, expiresAtMs: null,
    stripeCustomerId: session.customer || null, stripeSubscriptionId: null, updatedAtMs: eventMs,
  });
  await recomputePlan(env, accountId);
}

async function applySubscription(env: Env, sub: any, eventType: string, eventMs: number): Promise<void> {
  const accountId = await existingAccountId(env, sub.metadata?.account_id);
  const productId = sub.metadata?.product_id || sub.items?.data?.[0]?.price?.lookup_key || '';
  const plan = planForProductId(productId);
  if (!plan || !accountId) return;

  const existing = await getEntitlement(env, accountId, 'stripe');
  // Another live Stripe purchase (a lifetime, or a newer subscription) owns the row: this event is about an old one.
  if (existing && isActive(existing.expires_at_ms) && existing.stripe_subscription_id !== sub.id) return;

  const live = eventType !== 'customer.subscription.deleted' && LIVE_STATUSES.has(sub.status);
  // Newer Stripe API versions moved the period end onto the subscription item.
  const periodEndS = sub.items?.data?.[0]?.current_period_end ?? sub.current_period_end;
  const expiresAtMs = live
    ? (typeof periodEndS === 'number' ? periodEndS * 1000 + RENEWAL_GRACE_MS : null)
    : Math.min(Date.now(), ((sub.ended_at ?? sub.canceled_at ?? eventMs / 1000) as number) * 1000);
  await setEntitlement(env, accountId, {
    source: 'stripe', productId, plan, expiresAtMs,
    stripeCustomerId: typeof sub.customer === 'string' ? sub.customer : sub.customer?.id ?? null,
    stripeSubscriptionId: sub.id, updatedAtMs: eventMs,
  });
  await recomputePlan(env, accountId);
}

async function handleWebhook(request: Request, env: Env): Promise<Response> {
  if (!env.STRIPE_WEBHOOK_SECRET) return json({ error: 'Webhook non configuré.' }, 503);
  const payload = await request.text();
  const valid = await verifyStripeSignature(payload, request.headers.get('Stripe-Signature') || '', env.STRIPE_WEBHOOK_SECRET);
  if (!valid) return json({ error: 'Signature invalide.' }, 400);
  const event = JSON.parse(payload);
  const eventMs = (typeof event.created === 'number' ? event.created : Math.floor(Date.now() / 1000)) * 1000;
  const object = event.data?.object ?? {};
  switch (event.type) {
    case 'checkout.session.completed':
      await applyLifetimePurchase(env, object, eventMs);
      break;
    case 'customer.subscription.created':
    case 'customer.subscription.updated':
    case 'customer.subscription.deleted':
      await applySubscription(env, object, event.type, eventMs);
      break;
    default:
      break;
  }
  return json({ received: true });
}

export async function handleStripeApi(request: Request, env: Env, url: URL, accountId: string | null): Promise<Response> {
  if (request.method !== 'POST') return json({ error: 'Route introuvable' }, 404);
  const route = url.pathname.slice('/api/billing/stripe/'.length);
  if (route === 'webhook') return handleWebhook(request, env);
  if (!accountId) return json({ error: 'Non authentifié' }, 401);
  if (!env.STRIPE_SECRET_KEY) return json({ error: 'L’abonnement en ligne n’est pas encore ouvert.' }, 503);
  try {
    if (route === 'checkout') return await createCheckout(request, env, url, accountId);
    if (route === 'portal') return await createPortal(env, url, accountId);
  } catch (error) {
    console.error(JSON.stringify({ stripe: 'request_failed', route, accountId, error: String(error) }));
    return json({ error: 'Le paiement en ligne ne répond pas. Réessayez dans un instant.' }, 502);
  }
  return json({ error: 'Route introuvable' }, 404);
}
