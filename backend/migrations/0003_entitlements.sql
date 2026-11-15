-- Entitlements (ADR 0030): one row per purchase source; accounts.plan becomes the best active row,
-- recomputed by the Worker after every change. COPIES today's plans, drops nothing.
CREATE TABLE IF NOT EXISTS entitlements (
    account_id TEXT NOT NULL,
    source TEXT NOT NULL, -- apple | stripe | admin
    product_id TEXT NOT NULL,
    plan TEXT NOT NULL, -- pro | ultra
    expires_at_ms INTEGER, -- NULL = no end (lifetime, open admin grant)
    stripe_customer_id TEXT,
    stripe_subscription_id TEXT,
    updated_at_ms INTEGER NOT NULL,
    PRIMARY KEY (account_id, source),
    FOREIGN KEY (account_id) REFERENCES accounts(id) ON DELETE CASCADE
);

INSERT OR IGNORE INTO entitlements (account_id, source, product_id, plan, expires_at_ms, updated_at_ms)
SELECT id,
       CASE WHEN plan_product_id LIKE 'plaid.%' THEN 'apple' ELSE 'admin' END,
       COALESCE(plan_product_id, 'admin.grant'),
       plan,
       plan_expires_at_ms,
       CAST(strftime('%s', 'now') AS INTEGER) * 1000
FROM accounts
WHERE plan IN ('pro', 'ultra');
