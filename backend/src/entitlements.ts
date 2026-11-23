/**
 * Entitlements (ADR 0030): one row per purchase source. `accounts.plan` caches the best active row so every
 * reader (apps, portal, admin) keeps reading one column.
 */

import { parsePlan } from './shared.ts';
import { alertOwner, isTest, saleMessage } from './alerts.ts';
import { recordEvent } from './metrics.ts';
import type { Env, PlaidPlan } from './shared.ts';

export type EntitlementSource = 'apple' | 'stripe' | 'admin';

export interface Entitlement {
  source: EntitlementSource;
  productId: string;
  plan: PlaidPlan;
  expiresAtMs: number | null;
  stripeCustomerId?: string | null;
  stripeSubscriptionId?: string | null;
  /** The PaymentIntent of a one-time (lifetime) purchase. */
  stripePaymentIntentId?: string | null;
  /** Apple's id of the purchase: one purchase unlocks one account. */
  appleOriginalTransactionId?: string | null;
  /** Ordering stamp: a write older than the stored row is ignored. */
  updatedAtMs?: number;
  /** Where the sale happened (Apple `Production`/`Sandbox`, Stripe `live`/`test`): shown in the sale alert, not stored. */
  environment?: string;
  /** The purchase starts with the launch offer's free week (ADR 0039): reported apart, not stored. */
  trial?: boolean;
}

export const ADMIN_PRODUCT_ID = 'admin.grant';

export function rankPlan(plan: PlaidPlan): number {
  return plan === 'ultra' ? 2 : plan === 'pro' ? 1 : 0;
}

/** Apple product ids double as Stripe price lookup keys: one catalogue for both stores. */
export function planForProductId(productId: string): PlaidPlan | null {
  switch (productId) {
    case 'plaid.pro.monthly':
    case 'plaid.pro.yearly':
      return 'pro';
    case 'plaid.ultra.monthly':
    case 'plaid.ultra.yearly':
    case 'plaid.ultra.lifetime':
      return 'ultra';
    default:
      return null;
  }
}

export function isActive(expiresAtMs: unknown, now = Date.now()): boolean {
  return typeof expiresAtMs !== 'number' || expiresAtMs <= 0 || expiresAtMs >= now;
}

export async function getEntitlement(env: Env, accountId: string, source: EntitlementSource): Promise<any | null> {
  return env.DB.prepare('SELECT * FROM entitlements WHERE account_id = ? AND source = ?').bind(accountId, source).first();
}

async function lastSaleWasTrial(env: Env, accountId: string, source: string, productId: string): Promise<boolean> {
  const last: any = await env.DB.prepare(
    "SELECT detail FROM events WHERE name = 'sale' AND account_id = ? AND json_extract(detail, '$.source') = ? ORDER BY at_ms DESC LIMIT 1"
  ).bind(accountId, source).first();
  const detail = last ? JSON.parse(last.detail) : null;
  return Boolean(detail?.trial && detail.productId === productId);
}

export async function setEntitlement(env: Env, accountId: string, e: Entitlement): Promise<void> {
  // The app posts its purchase again at every launch and Stripe at every renewal: only a new product is news.
  const isNewSale = e.source !== 'admin' && (
    (await getEntitlement(env, accountId, e.source))?.product_id !== e.productId
    // The free week ended and the same product is now paid: that is the sale.
    // A trial cancelled before its end arrives here too, already expired: not a sale.
    || (!e.trial && isActive(e.expiresAtMs) && await lastSaleWasTrial(env, accountId, e.source, e.productId))
  );
  await env.DB.prepare(
    `INSERT INTO entitlements (account_id, source, product_id, plan, expires_at_ms, stripe_customer_id, stripe_subscription_id, stripe_payment_intent_id, apple_original_transaction_id, updated_at_ms)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
     ON CONFLICT(account_id, source) DO UPDATE SET
       product_id = excluded.product_id,
       plan = excluded.plan,
       expires_at_ms = excluded.expires_at_ms,
       stripe_customer_id = COALESCE(excluded.stripe_customer_id, stripe_customer_id),
       stripe_subscription_id = excluded.stripe_subscription_id,
       stripe_payment_intent_id = excluded.stripe_payment_intent_id,
       apple_original_transaction_id = excluded.apple_original_transaction_id,
       updated_at_ms = excluded.updated_at_ms
     WHERE excluded.updated_at_ms >= entitlements.updated_at_ms`
  ).bind(
    accountId, e.source, e.productId, e.plan, e.expiresAtMs,
    e.stripeCustomerId ?? null, e.stripeSubscriptionId ?? null, e.stripePaymentIntentId ?? null,
    e.appleOriginalTransactionId ?? null,
    e.updatedAtMs ?? Date.now()
  ).run();
  if (isNewSale) {
    await recordEvent(env, 'sale', accountId, { productId: e.productId, source: e.source, test: isTest(e.environment), trial: Boolean(e.trial) });
    await alertOwner(env, saleMessage({ productId: e.productId, source: e.source, environment: e.environment, accountId, trial: e.trial }));
  }
}

/** Removes one source's row, optionally only when it holds `productId` (a refund of another product keeps it). */
export async function removeEntitlement(env: Env, accountId: string, source: EntitlementSource, productId?: string): Promise<void> {
  if (productId) {
    await env.DB.prepare('DELETE FROM entitlements WHERE account_id = ? AND source = ? AND product_id = ?')
      .bind(accountId, source, productId).run();
  } else {
    await env.DB.prepare('DELETE FROM entitlements WHERE account_id = ? AND source = ?').bind(accountId, source).run();
  }
}

/** Writes the best active entitlement into `accounts.plan` and returns it. */
export async function recomputePlan(env: Env, accountId: string, now = Date.now()): Promise<{ plan: PlaidPlan; expiresAtMs: number | null; source: EntitlementSource | null }> {
  const rows = (await env.DB.prepare('SELECT source, product_id, plan, expires_at_ms FROM entitlements WHERE account_id = ?')
    .bind(accountId).all()).results as any[];
  let best: any = null;
  for (const row of rows) {
    if (!isActive(row.expires_at_ms, now)) continue;
    const better = !best
      || rankPlan(parsePlan(row.plan)) > rankPlan(parsePlan(best.plan))
      // Same plan: the one that lasts longer (no end beats any end).
      || (row.plan === best.plan && (row.expires_at_ms == null || (best.expires_at_ms != null && row.expires_at_ms > best.expires_at_ms)));
    if (better) best = row;
  }
  const plan = best ? parsePlan(best.plan) : 'free';
  const expiresAtMs = best?.expires_at_ms ?? null;
  const productId = best ? (best.source === 'stripe' ? `stripe:${best.product_id}` : best.product_id) : null;
  await env.DB.prepare(
    'UPDATE accounts SET plan = ?, plan_expires_at_ms = ?, plan_product_id = ?, updated_at = CURRENT_TIMESTAMP WHERE id = ?'
  ).bind(plan, expiresAtMs, productId, accountId).run();
  return { plan, expiresAtMs, source: best?.source ?? null };
}
