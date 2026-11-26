-- Extensions of one profile (ADR 0062): a profile with its own list uses it instead of the account's, so someone
-- watching elsewhere can bring their own provider account. A new table: the addons table is not touched.
CREATE TABLE IF NOT EXISTS profile_addons (
    account_id TEXT NOT NULL,
    profile_id TEXT NOT NULL, -- lowercase UUID, as in profiles.id
    manifest_url TEXT NOT NULL,
    installed_at DATETIME DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (account_id, profile_id, manifest_url),
    FOREIGN KEY (account_id) REFERENCES accounts(id) ON DELETE CASCADE
);
