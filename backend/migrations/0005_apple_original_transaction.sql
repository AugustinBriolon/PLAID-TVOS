-- Apple purchases are bound to the account that claimed them (ADR 0030): a signed transaction is not secret,
-- so without this one purchase could unlock every account it is posted to. Adds a column and an index; drops nothing.
ALTER TABLE entitlements ADD COLUMN apple_original_transaction_id TEXT;
CREATE UNIQUE INDEX IF NOT EXISTS entitlements_by_apple_original_transaction
  ON entitlements (apple_original_transaction_id) WHERE apple_original_transaction_id IS NOT NULL;
