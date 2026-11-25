/**
 * Apple purchases → entitlements (ADR 0030): one writer for the transaction the app posts and for the
 * App Store Server Notifications Apple sends by itself (renewal, expiry, refund).
 */

import { verifyAppleNotification, type VerifyOptions } from './apple-jws.ts';
import { getEntitlement, isActive, planForProductId, rankPlan, recomputePlan, removeEntitlement, setEntitlement } from './entitlements.ts';
import { json, parsePlan, type Env } from './shared.ts';

/** The account App Review signs in with: it buys in Sandbox, so its purchases stay accepted after the launch switch. */
export const REVIEW_ACCOUNT_EMAIL = 'review@plaid-tv.app';

export function appleVerifyOptions(env: Env): VerifyOptions {
  return { rootSha256: env.APPLE_ROOT_CA_SHA256, rejectSandbox: env.APPLE_REJECT_SANDBOX === '1' };
}

/**
 * Options for a purchase posted by an account. With the launch switch on, Sandbox stays open to the App Review
 * account and to the addresses in `APPLE_SANDBOX_EMAILS` (comma-separated, e.g. the owner testing a TestFlight
 * build): every later version is reviewed with Sandbox purchases, and refusing them would get it rejected.
 */
export async function appleVerifyOptionsFor(env: Env, accountId: string): Promise<VerifyOptions> {
  const options = appleVerifyOptions(env);
  if (!options.rejectSandbox) return options;
  const account: any = await env.DB.prepare('SELECT email FROM accounts WHERE id = ?').bind(accountId).first();
  const email = String(account?.email ?? '').trim().toLowerCase();
  const allowed = [REVIEW_ACCOUNT_EMAIL, ...(env.APPLE_SANDBOX_EMAILS ?? '').split(',')].map((e) => e.trim().toLowerCase()).filter(Boolean);
  return allowed.includes(email) ? { ...options, rejectSandbox: false } : options;
}

async function appleOwner(env: Env, originalTransactionId: string): Promise<string | null> {
  const row: any = await env.DB.prepare(
    "SELECT account_id FROM entitlements WHERE source = 'apple' AND apple_original_transaction_id = ?"
  ).bind(originalTransactionId).first();
  return row?.account_id ?? null;
}

/** Applies a verified transaction to `accountId` and refreshes its cached plan. */
export async function applyAppleTransaction(env: Env, accountId: string, payload: any): Promise<'applied' | 'unknown_product' | 'purchase_claimed'> {
  const productId = typeof payload.productId === 'string' ? payload.productId : '';
  const reportedPlan = planForProductId(productId);
  if (!reportedPlan) return 'unknown_product';
  const expiresAtMs = productId.endsWith('.lifetime') ? null : payload.expiresDate == null ? null : Number(payload.expiresDate);
  const ended = payload.revocationDate || (expiresAtMs != null && !Number.isNaN(expiresAtMs) && expiresAtMs < Date.now());
  if (ended) {
    // Only the refunded or expired product loses its row: admin, Stripe and other Apple products stay.
    await removeEntitlement(env, accountId, 'apple', productId);
  } else {
    const originalTransactionId = typeof payload.originalTransactionId === 'string' ? payload.originalTransactionId : null;
    // A signed transaction is not secret: without this, one purchase could unlock every account it is posted to.
    const owner = originalTransactionId ? await appleOwner(env, originalTransactionId) : null;
    if (owner && owner !== accountId) return 'purchase_claimed';
    const existing = await getEntitlement(env, accountId, 'apple');
    // A stale Pro restore must not overwrite an active Apple Ultra.
    const keepExisting = existing && isActive(existing.expires_at_ms) && rankPlan(parsePlan(existing.plan)) > rankPlan(reportedPlan);
    if (!keepExisting) {
      await setEntitlement(env, accountId, {
        source: 'apple', productId, plan: reportedPlan, expiresAtMs,
        appleOriginalTransactionId: originalTransactionId,
        environment: typeof payload.environment === 'string' ? payload.environment : undefined,
        // offerType 1 is an introductory offer; the launch offer is a free trial (ADR 0039).
        trial: payload.offerType === 1 && payload.offerDiscountType === 'FREE_TRIAL',
      });
    }
  }
  await recomputePlan(env, accountId);
  return 'applied';
}

/**
 * `POST /api/billing/apple/notifications`. Not authenticated: Apple's signature is the proof.
 * The account is the one that already claimed the purchase; a purchase no app has posted yet is acknowledged and ignored.
 */
export async function handleAppleNotification(request: Request, env: Env): Promise<Response> {
  const { signedPayload } = (await request.json().catch(() => ({}))) as any;
  let notification: { type: string; transaction: any | null };
  try {
    if (typeof signedPayload !== 'string') throw new Error('missing signedPayload');
    notification = await verifyAppleNotification(signedPayload, appleVerifyOptions(env));
  } catch (error) {
    const reason = error instanceof Error ? error.message : String(error);
    // After the launch switch a Sandbox notification is expected (TestFlight, App Review): acknowledged so Apple
    // stops retrying it, and ignored.
    if (env.APPLE_REJECT_SANDBOX === '1' && reason === 'environment Sandbox') {
      console.log(JSON.stringify({ apple: 'notification', outcome: 'sandbox_ignored' }));
      return json({ received: true });
    }
    console.error(JSON.stringify({ apple: 'notification_rejected', reason }));
    return json({ error: 'Notification non reconnue.' }, 400);
  }
  const originalTransactionId = notification.transaction?.originalTransactionId;
  const accountId = typeof originalTransactionId === 'string' ? await appleOwner(env, originalTransactionId) : null;
  const outcome = accountId ? await applyAppleTransaction(env, accountId, notification.transaction) : 'ignored';
  console.log(JSON.stringify({ apple: 'notification', type: notification.type, outcome }));
  return json({ received: true });
}
