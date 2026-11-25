-- « Lire sur… »: a phone asks another Plaid screen of the account to play a title (ADR 0060). Adds a table; drops nothing.
CREATE TABLE IF NOT EXISTS cast_requests (
    id TEXT PRIMARY KEY,
    account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    target_session_id TEXT NOT NULL,
    payload TEXT NOT NULL, -- JSON: title, episode, source, position, tracks; may hold an extension's stream URL
    created_at_ms INTEGER NOT NULL,
    delivered_at_ms INTEGER
);
CREATE INDEX IF NOT EXISTS cast_requests_by_target ON cast_requests (target_session_id, delivered_at_ms, created_at_ms);
