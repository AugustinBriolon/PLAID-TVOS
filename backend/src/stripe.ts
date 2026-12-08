/**
 * Web subscriptions with Stripe (ADR 0030): Checkout to buy, the customer portal to manage, and a signed
 * webhook that writes the `stripe` entitlement. Plain `fetch` + WebCrypto: no SDK in the Worker.
 * Stripe prices carry lookup keys equal to the Apple product ids (`plaid.pro.monthly`, …).
 * Events resolve the account through its Stripe Customer (`accounts.stripe_customer_id`); metadata is a fallback.
 */

import { json, portalOrigin } from './shared.ts';
import { recordEvent } from './metrics.ts';
import type { Env } from './shared.ts';
import { getEntitlement, setEntitlement, recomputePlan, planForProductId, isActive } from './entitlements.ts';

const STRIPE_API = 'https://api.stripe.com/v1';
/** Pinned so event and object shapes do not change with the account's default version. */
export const STRIPE_VERSION = '2026-08-26.dahlia';
/** Micro-entreprise under the VAT franchise: every invoice must say so (French tax code, article 293 B). */
export const INVOICE_FOOTER = 'TVA non applicable, art. 293 B du CGI';

/** Tags portal checkouts in the Stripe Dashboard. */
const INTEGRATION_IDENTIFIER = 'plaid-web-portal-qhzkmwtr';
const SIGNATURE_TOLERANCE_S = 5 * 60;
/** Launch offer (ADR 0039): a first web purchase of a yearly plan starts with a free week. */
export const TRIAL_DAYS = 7;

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
      'Stripe-Version': STRIPE_VERSION,
      ...(method === 'GET' ? {} : { 'Content-Type': 'application/x-www-form-urlencoded' }),
    },
    body: method === 'GET' ? undefined : body,
  });
  const data: any = await res.json().catch(() => ({}));
  if (!res.ok) {
    throw Object.assign(new Error(`stripe ${method} ${path}: ${res.status} ${data?.error?.message || ''}`), {
      code: data?.error?.code, param: data?.error?.param,
    });
  }
  return data;
}

/** A customer id Stripe does not know: one created with the sandbox key before the switch to live mode. */
function isUnknownCustomer(error: any): boolean {
  return error?.code === 'resource_missing' && error?.param === 'customer';
}

/** Forgets a customer id Stripe does not know, so the next checkout creates one in the current mode. */
async function forgetCustomer(env: Env, accountId: string, customerId: string): Promise<void> {
  await env.DB.batch([
    env.DB.prepare('UPDATE accounts SET stripe_customer_id = NULL WHERE id = ? AND stripe_customer_id = ?').bind(accountId, customerId),
    env.DB.prepare("UPDATE entitlements SET stripe_customer_id = NULL WHERE account_id = ? AND source = 'stripe' AND stripe_customer_id = ?")
      .bind(accountId, customerId),
  ]);
  console.log(JSON.stringify({ stripe: 'unknown_customer_forgotten', accountId }));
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

function idOf(value: any): string | null {
  return typeof value === 'string' ? value : typeof value?.id === 'string' ? value.id : null;
}

/** Resolves the account from the Stripe Customer, falling back to metadata and remembering the customer then. */
async function accountFor(env: Env, customerId: string | null, metadataAccountId: unknown): Promise<string | null> {
  if (customerId) {
    const byCustomer: any = await env.DB.prepare('SELECT id FROM accounts WHERE stripe_customer_id = ?').bind(customerId).first();
    if (byCustomer) return byCustomer.id;
  }
  if (typeof metadataAccountId !== 'string' || !metadataAccountId) return null;
  const byMetadata: any = await env.DB.prepare('SELECT id FROM accounts WHERE id = ?').bind(metadataAccountId).first();
  if (!byMetadata) return null;
  if (customerId) {
    await env.DB.prepare('UPDATE accounts SET stripe_customer_id = ? WHERE id = ? AND stripe_customer_id IS NULL')
      .bind(customerId, byMetadata.id).run();
  }
  return byMetadata.id;
}

/** One Stripe Customer per account, created before the first checkout. */
async function ensureCustomer(env: Env, accountId: string): Promise<string> {
  const account: any = await env.DB.prepare('SELECT email, stripe_customer_id FROM accounts WHERE id = ?').bind(accountId).first();
  if (account?.stripe_customer_id) return account.stripe_customer_id;
  const customer = await stripe(env, 'POST', '/customers', {
    email: account?.email || '', 'metadata[account_id]': accountId,
    // Subscription invoices take the customer's footer.
    'invoice_settings[footer]': INVOICE_FOOTER,
  });
  await env.DB.prepare('UPDATE accounts SET stripe_customer_id = ? WHERE id = ? AND stripe_customer_id IS NULL')
    .bind(customer.id, accountId).run();
  // A concurrent checkout may have stored its customer first: keep the stored one.
  const stored: any = await env.DB.prepare('SELECT stripe_customer_id FROM accounts WHERE id = ?').bind(accountId).first();
  return stored?.stripe_customer_id || customer.id;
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
export async function stripeBillingState(env: Env, accountId: string): Promise<{ webCheckout: boolean; manageable: boolean; active: boolean; trialEligible: boolean }> {
  const row = await getEntitlement(env, accountId, 'stripe');
  return {
    webCheckout: Boolean(env.STRIPE_SECRET_KEY),
    // Only after a purchase: an abandoned checkout leaves a customer with nothing to manage.
    manageable: Boolean(env.STRIPE_SECRET_KEY && row?.stripe_customer_id),
    active: Boolean(row && isActive(row.expires_at_ms)),
    // One free week per account on the web: any earlier web purchase, even ended, uses it up.
    trialEligible: !row,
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
  const prices = await stripe(env, 'GET', '/prices', { 'lookup_keys[]': productId, active: 'true', limit: '1' });
  const price = prices?.data?.[0];
  if (!price?.id) return json({ error: 'Offre indisponible pour le moment.' }, 503);
  const lifetime = productId.endsWith('.lifetime');
  const params: Record<string, string> = {
    mode: lifetime ? 'payment' : 'subscription',
    customer: await ensureCustomer(env, accountId),
    'line_items[0][price]': price.id,
    'line_items[0][quantity]': '1',
    success_url: `${portalOrigin(url)}/?billing=success#compte`,
    cancel_url: `${portalOrigin(url)}/#compte`,
    client_reference_id: accountId,
    'metadata[account_id]': accountId,
    'metadata[product_id]': productId,
    integration_identifier: INTEGRATION_IDENTIFIER,
    locale: 'fr',
  };
  if (lifetime) {
    // A one-time payment makes no invoice unless asked: the buyer gets one, with the VAT mention.
    params['invoice_creation[enabled]'] = 'true';
    params['invoice_creation[invoice_data][footer]'] = INVOICE_FOOTER;
  } else {
    // Stripe's recommended billing mode: predictable prorations on portal plan changes.
    params['subscription_data[billing_mode][type]'] = 'flexible';
    params['subscription_data[metadata][account_id]'] = accountId;
    params['subscription_data[metadata][product_id]'] = productId;
    if (!existing && productId.endsWith('.yearly')) params['subscription_data[trial_period_days]'] = String(TRIAL_DAYS);
  }
  await recordEvent(env, 'checkout_started', accountId, { productId });
  try {
    return json({ url: (await stripe(env, 'POST', '/checkout/sessions', params)).url });
  } catch (error) {
    if (!isUnknownCustomer(error)) throw error;
    await forgetCustomer(env, accountId, params.customer);
    params.customer = await ensureCustomer(env, accountId);
    return json({ url: (await stripe(env, 'POST', '/checkout/sessions', params)).url });
  }
}

async function createPortal(env: Env, url: URL, accountId: string): Promise<Response> {
  const account: any = await env.DB.prepare('SELECT stripe_customer_id FROM accounts WHERE id = ?').bind(accountId).first();
  const customer = account?.stripe_customer_id || (await getEntitlement(env, accountId, 'stripe'))?.stripe_customer_id;
  if (!customer) return json({ error: 'Aucun abonnement web sur ce compte.' }, 404);
  try {
    const session = await stripe(env, 'POST', '/billing_portal/sessions', { customer, return_url: `${portalOrigin(url)}/#compte` });
    return json({ url: session.url });
  } catch (error) {
    if (!isUnknownCustomer(error)) throw error;
    await forgetCustomer(env, accountId, customer);
    return json({ error: 'Aucun abonnement web sur ce compte.' }, 404);
  }
}

/** `live` or `test`, from the `livemode` flag every Stripe object carries; shown in the sale alert. */
function stripeMode(object: any): string | undefined {
  return typeof object?.livemode === 'boolean' ? (object.livemode ? 'live' : 'test') : undefined;
}

/** Lifetime purchase: `checkout.session.completed` or, for delayed methods (SEPA…), `async_payment_succeeded`. */
async function applyLifetimePurchase(env: Env, session: any, eventMs: number): Promise<void> {
  // A delayed-notification payment completes the session while still unpaid: wait for async_payment_succeeded.
  if (session.mode !== 'payment' || session.payment_status === 'unpaid') return;
  const customerId = idOf(session.customer);
  const accountId = await accountFor(env, customerId, session.metadata?.account_id || session.client_reference_id);
  const productId = session.metadata?.product_id || '';
  const plan = planForProductId(productId);
  if (!plan || !accountId) return;
  await setEntitlement(env, accountId, {
    source: 'stripe', productId, plan, expiresAtMs: null,
    stripeCustomerId: customerId, stripeSubscriptionId: null,
    stripePaymentIntentId: idOf(session.payment_intent), updatedAtMs: eventMs,
    environment: stripeMode(session),
  });
  await recomputePlan(env, accountId);
}

async function applySubscription(env: Env, sub: any, ended: boolean, eventMs: number): Promise<void> {
  const customerId = idOf(sub.customer);
  const accountId = await accountFor(env, customerId, sub.metadata?.account_id);
  // The price wins over metadata: a plan change in the customer portal keeps the checkout's metadata.
  const productId = sub.items?.data?.[0]?.price?.lookup_key || sub.metadata?.product_id || '';
  const plan = planForProductId(productId);
  if (!plan || !accountId) return;

  const existing = await getEntitlement(env, accountId, 'stripe');
  // Another live Stripe purchase (a lifetime, or a newer subscription) owns the row: this event is about an old one.
  if (existing && isActive(existing.expires_at_ms) && existing.stripe_subscription_id !== sub.id) return;

  const live = !ended && LIVE_STATUSES.has(sub.status);
  // On current API versions the period end lives on the subscription item.
  const periodEndS = sub.items?.data?.[0]?.current_period_end ?? sub.current_period_end;
  const expiresAtMs = live
    ? (typeof periodEndS === 'number' ? periodEndS * 1000 + RENEWAL_GRACE_MS : null)
    : Math.min(Date.now(), ((sub.ended_at ?? sub.canceled_at ?? eventMs / 1000) as number) * 1000);
  await setEntitlement(env, accountId, {
    source: 'stripe', productId, plan, expiresAtMs,
    stripeCustomerId: customerId, stripeSubscriptionId: sub.id, updatedAtMs: eventMs,
    environment: stripeMode(sub), trial: sub.status === 'trialing',
  });
  await recomputePlan(env, accountId);
}

/** Renewals and failed payments: re-read the subscription so the stored period end follows Stripe. */
async function applyInvoice(env: Env, invoice: any, eventMs: number): Promise<void> {
  const subscriptionId = idOf(invoice.parent?.subscription_details?.subscription) ?? idOf(invoice.subscription);
  if (!subscriptionId) return;
  const sub = await stripe(env, 'GET', `/subscriptions/${encodeURIComponent(subscriptionId)}`);
  await applySubscription(env, sub, false, eventMs);
}

/** A refunded or disputed lifetime payment withdraws the plan; the row stays for the customer id. */
async function withdrawLifetime(env: Env, paymentIntentId: string | null, eventMs: number): Promise<void> {
  if (!paymentIntentId) return;
  const row: any = await env.DB.prepare(
    "SELECT account_id, product_id, plan, stripe_customer_id FROM entitlements WHERE source = 'stripe' AND stripe_payment_intent_id = ?"
  ).bind(paymentIntentId).first();
  if (!row) return;
  await setEntitlement(env, row.account_id, {
    source: 'stripe', productId: row.product_id, plan: row.plan, expiresAtMs: Math.min(Date.now(), eventMs),
    stripeCustomerId: row.stripe_customer_id, stripeSubscriptionId: null,
    stripePaymentIntentId: paymentIntentId, updatedAtMs: eventMs,
  });
  await recomputePlan(env, row.account_id);
}

async function handleWebhook(request: Request, env: Env): Promise<Response> {
  if (!env.STRIPE_WEBHOOK_SECRET) return json({ error: 'Webhook non configuré.' }, 503);
  const payload = await request.text();
  const valid = await verifyStripeSignature(payload, request.headers.get('Stripe-Signature') || '', env.STRIPE_WEBHOOK_SECRET);
  if (!valid) return json({ error: 'Signature invalide.' }, 400);
  const event = JSON.parse(payload);
  const eventMs = (typeof event.created === 'number' ? event.created : Math.floor(Date.now() / 1000)) * 1000;
  const object = event.data?.object ?? {};
  try {
    switch (event.type) {
      case 'checkout.session.completed':
      case 'checkout.session.async_payment_succeeded':
        await applyLifetimePurchase(env, object, eventMs);
        break;
      case 'customer.subscription.created':
      case 'customer.subscription.updated':
      case 'customer.subscription.deleted':
        await applySubscription(env, object, event.type === 'customer.subscription.deleted', eventMs);
        break;
      case 'invoice.paid':
      case 'invoice.payment_failed':
        await applyInvoice(env, object, eventMs);
        break;
      case 'charge.refunded':
        // A partial refund (a goodwill gesture) keeps the plan.
        if (object.refunded === true) await withdrawLifetime(env, idOf(object.payment_intent), eventMs);
        break;
      case 'charge.dispute.created':
        await withdrawLifetime(env, idOf(object.payment_intent), eventMs);
        break;
      default:
        // checkout.session.async_payment_failed lands here on purpose: nothing was granted for an unpaid session.
        break;
    }
  } catch (error) {
    // 500 makes Stripe retry the event later.
    console.error(JSON.stringify({ stripe: 'webhook_failed', type: event.type, id: event.id, error: String(error) }));
    return json({ error: 'Traitement impossible, Stripe réessaiera.' }, 500);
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
