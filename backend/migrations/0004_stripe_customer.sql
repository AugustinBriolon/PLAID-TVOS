-- Stripe events resolve the account through its Stripe Customer, metadata is only a fallback (ADR 0030).
-- The lifetime purchase keeps its PaymentIntent so a refund or dispute of that payment can withdraw it.
-- Adds columns and copies; drops nothing.
ALTER TABLE accounts ADD COLUMN stripe_customer_id TEXT;
CREATE UNIQUE INDEX IF NOT EXISTS accounts_by_stripe_customer ON accounts (stripe_customer_id);
ALTER TABLE entitlements ADD COLUMN stripe_payment_intent_id TEXT;

UPDATE accounts SET stripe_customer_id = (
  SELECT e.stripe_customer_id FROM entitlements e
  WHERE e.account_id = accounts.id AND e.source = 'stripe' AND e.stripe_customer_id IS NOT NULL
)
WHERE stripe_customer_id IS NULL;
