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
