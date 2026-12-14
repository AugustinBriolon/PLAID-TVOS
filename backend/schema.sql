-- Comptes du foyer
CREATE TABLE IF NOT EXISTS accounts (
    id TEXT PRIMARY KEY,
    email TEXT UNIQUE NOT NULL,
    nickname TEXT,
    password_hash TEXT NOT NULL,
    plan TEXT NOT NULL DEFAULT 'free', -- free | pro | ultra
    plan_expires_at_ms INTEGER,
    plan_product_id TEXT,
    stripe_customer_id TEXT, -- ADR 0030: Stripe events resolve the account through it
    created_at DATETIME DEFAULT CURRENT_TIMESTAMP,
    updated_at DATETIME DEFAULT CURRENT_TIMESTAMP
);

-- Codes d'appairage temporaires pour Apple TV
CREATE TABLE IF NOT EXISTS pairing_codes (
    code TEXT PRIMARY KEY,
    account_id TEXT,
    status TEXT DEFAULT 'pending', -- 'pending', 'authorized', 'consumed', 'denied'
    device_name TEXT,
    poll_secret TEXT, -- required at /api/device/poll when set (migration 0014)
    expires_at DATETIME NOT NULL,
    created_at DATETIME DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (account_id) REFERENCES accounts(id) ON DELETE CASCADE
);

-- Profils du foyer
CREATE TABLE IF NOT EXISTS profiles (
    id TEXT NOT NULL,
    account_id TEXT NOT NULL,
    name TEXT NOT NULL,
    avatar_json TEXT NOT NULL,
    sort_order INTEGER DEFAULT 0,
    updated_at DATETIME DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (account_id, id),
    FOREIGN KEY (account_id) REFERENCES accounts(id) ON DELETE CASCADE
);

-- Progression de lecture (Reprendre la lecture)
CREATE TABLE IF NOT EXISTS playback_progress (
    account_id TEXT NOT NULL,
    profile_id TEXT NOT NULL,
    video_id TEXT NOT NULL,
    item_json TEXT NOT NULL,
    position REAL NOT NULL,
    duration REAL NOT NULL,
    updated_at DATETIME DEFAULT CURRENT_TIMESTAMP,
    updated_at_ms INTEGER,
    PRIMARY KEY (account_id, profile_id, video_id),
    FOREIGN KEY (account_id) REFERENCES accounts(id) ON DELETE CASCADE
);

-- "Ma liste" par profil
CREATE TABLE IF NOT EXISTS my_list (
    account_id TEXT NOT NULL,
    profile_id TEXT NOT NULL,
    item_id TEXT NOT NULL,
    item_json TEXT NOT NULL,
    added_at DATETIME DEFAULT CURRENT_TIMESTAMP,
    updated_at_ms INTEGER,
    PRIMARY KEY (account_id, profile_id, item_id),
    FOREIGN KEY (account_id) REFERENCES accounts(id) ON DELETE CASCADE
);

-- Tombstones pour propager les suppressions multi-écrans sans réapparition
CREATE TABLE IF NOT EXISTS sync_tombstones (
    account_id TEXT NOT NULL,
    profile_id TEXT NOT NULL,
    entity_type TEXT NOT NULL, -- 'my_list' | 'progress' | 'profile'
    entity_id TEXT NOT NULL,
    deleted_at_ms INTEGER NOT NULL,
    PRIMARY KEY (account_id, profile_id, entity_type, entity_id),
    FOREIGN KEY (account_id) REFERENCES accounts(id) ON DELETE CASCADE
);

-- Sessions d'appareils (ADR 0022): every token issued since this migration names a session,
-- so one device can be signed out without touching the others.
CREATE TABLE IF NOT EXISTS sessions (
    id TEXT PRIMARY KEY,
    account_id TEXT NOT NULL,
    device_name TEXT NOT NULL,
    device_model TEXT,
    device_kind TEXT NOT NULL DEFAULT 'tv', -- tv | browser
    display_name TEXT,
    created_at_ms INTEGER NOT NULL,
    last_seen_at_ms INTEGER NOT NULL,
    revoked_at_ms INTEGER,
    cast_seen_at_ms INTEGER, -- « Lire sur… » receiver last seen (migration 0012)
    revoked_reason TEXT, -- 'limit' when pushed out by the device limit (migration 0014)
    app_version TEXT, -- « ios 1.5 (202612…) », NULL before the X-App-Version header (migration 0016)
    api_host TEXT, -- host the device last called: plaidtv.com or the old plaid-tv.pages.dev (migration 0016)
    FOREIGN KEY (account_id) REFERENCES accounts(id) ON DELETE CASCADE
);

CREATE INDEX IF NOT EXISTS sessions_by_account ON sessions (account_id, revoked_at_ms);
CREATE INDEX IF NOT EXISTS sessions_by_account_kind ON sessions (account_id, device_kind, revoked_at_ms);

-- Addons / extensions configurés
CREATE TABLE IF NOT EXISTS addons (
    account_id TEXT NOT NULL,
    manifest_url TEXT NOT NULL,
    installed_at DATETIME DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (account_id, manifest_url),
    FOREIGN KEY (account_id) REFERENCES accounts(id) ON DELETE CASCADE
);

-- Extensions of one profile (ADR 0062, migration 0013): a profile with its own list uses it instead of the account's, so someone
-- watching elsewhere can bring their own provider account. A new table: the addons table is not touched.
CREATE TABLE IF NOT EXISTS profile_addons (
    account_id TEXT NOT NULL,
    profile_id TEXT NOT NULL, -- lowercase UUID, as in profiles.id
    manifest_url TEXT NOT NULL,
    installed_at DATETIME DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (account_id, profile_id, manifest_url),
    FOREIGN KEY (account_id) REFERENCES accounts(id) ON DELETE CASCADE
);

-- Purchases per source (ADR 0030); accounts.plan caches the best active row.
CREATE TABLE IF NOT EXISTS entitlements (
    account_id TEXT NOT NULL,
    source TEXT NOT NULL, -- apple | stripe | admin
    product_id TEXT NOT NULL,
    plan TEXT NOT NULL, -- pro | ultra
    expires_at_ms INTEGER, -- NULL = no end (lifetime, open admin grant)
    stripe_customer_id TEXT,
    stripe_subscription_id TEXT,
    stripe_payment_intent_id TEXT, -- lifetime purchase, withdrawn on refund or dispute
    apple_original_transaction_id TEXT, -- one Apple purchase unlocks one account
    updated_at_ms INTEGER NOT NULL,
    PRIMARY KEY (account_id, source),
    FOREIGN KEY (account_id) REFERENCES accounts(id) ON DELETE CASCADE
);

CREATE UNIQUE INDEX IF NOT EXISTS accounts_by_stripe_customer ON accounts (stripe_customer_id);
CREATE UNIQUE INDEX IF NOT EXISTS entitlements_by_apple_original_transaction
    ON entitlements (apple_original_transaction_id) WHERE apple_original_transaction_id IS NOT NULL;

-- Extensions whose streams the iPhone and iPad app may save for offline viewing (ADR 0037).
CREATE TABLE IF NOT EXISTS download_allowlist (
    prefix TEXT PRIMARY KEY, -- extension URL prefix, https, without a trailing slash or /manifest.json
    added_at_ms INTEGER NOT NULL
);
-- The Creative Commons demo extension (Blender Foundation open movies).
INSERT OR IGNORE INTO download_allowlist (prefix, added_at_ms) VALUES ('https://plaid-tv.pages.dev/demo', 0);

-- Launch measurements (ADR 0038): sales, web checkouts started, devices signed out by a plan limit. Adds a table; drops nothing.
CREATE TABLE IF NOT EXISTS events (
    name TEXT NOT NULL, -- sale | checkout_started | limit_kick
    account_id TEXT,
    detail TEXT, -- JSON, never an e-mail address
    at_ms INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS events_by_name_time ON events (name, at_ms);

-- "J'aime" / "Je n'aime pas" synced across a household's screens (ADR 0040). Adds a table; drops nothing.
CREATE TABLE IF NOT EXISTS title_feedback (
    account_id TEXT NOT NULL,
    profile_id TEXT NOT NULL, -- lowercase
    title_id TEXT NOT NULL,
    value TEXT, -- liked | disliked | NULL when withdrawn: the newest write wins
    item_json TEXT,
    updated_at_ms INTEGER NOT NULL,
    PRIMARY KEY (account_id, profile_id, title_id),
    FOREIGN KEY (account_id) REFERENCES accounts(id) ON DELETE CASCADE
);

-- Bug reports, ideas and crash reports sent from the apps and the support page (ADR 0055). Adds a table; drops nothing.
CREATE TABLE IF NOT EXISTS reports (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    kind TEXT NOT NULL, -- bug | idea | crash
    message TEXT NOT NULL,
    detail TEXT, -- JSON: platform, appVersion, device, os, and a crash's frames; never an e-mail address
    account_id TEXT REFERENCES accounts(id) ON DELETE SET NULL,
    contact TEXT, -- e-mail typed by a signed-out sender who wants an answer
    wants_reply INTEGER NOT NULL DEFAULT 0,
    replied INTEGER NOT NULL DEFAULT 0, -- the owner answered (migration 0010)
    sender TEXT NOT NULL, -- account id or hashed IP address: only for the rate limit
    status TEXT NOT NULL DEFAULT 'new', -- new | doing | done
    at_ms INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS reports_by_time ON reports (at_ms);
CREATE INDEX IF NOT EXISTS reports_by_sender ON reports (sender, at_ms);

-- « Lire sur… »: a phone asks another Plaid screen of the account to play a title (ADR 0060). Adds a table; drops nothing.
CREATE TABLE IF NOT EXISTS cast_requests (
    id TEXT PRIMARY KEY,
    account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    target_session_id TEXT NOT NULL,
    payload TEXT NOT NULL, -- JSON: title, episode, source, position, tracks; may hold an extension's stream URL
    created_at_ms INTEGER NOT NULL,
    delivered_at_ms INTEGER,
    outcome TEXT, -- 'started' | 'failed' reported by the receiving screen (ADR 0084)
    outcome_message TEXT
);
CREATE INDEX IF NOT EXISTS cast_requests_by_target ON cast_requests (target_session_id, delivered_at_ms, created_at_ms);

-- Editorial notices (ADR 0076): one row, the owner's latest signed list, served as is to the apps.
CREATE TABLE IF NOT EXISTS editorial_feed (
    id INTEGER PRIMARY KEY CHECK (id = 1),
    payload TEXT NOT NULL,      -- base64 of the signed JSON bytes
    signature TEXT NOT NULL,    -- base64 Ed25519 signature of those bytes
    issued_at_ms INTEGER NOT NULL,
    updated_at_ms INTEGER NOT NULL
);
