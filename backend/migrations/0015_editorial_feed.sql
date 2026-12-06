-- ADR 0076. Run before deploying the Worker that serves /api/editorial. Adds a table; drops nothing.
-- One row: the owner's latest signed list of editorial notices.
CREATE TABLE IF NOT EXISTS editorial_feed (
    id INTEGER PRIMARY KEY CHECK (id = 1),
    payload TEXT NOT NULL,      -- base64 of the signed JSON bytes
    signature TEXT NOT NULL,    -- base64 Ed25519 signature of those bytes
    issued_at_ms INTEGER NOT NULL,
    updated_at_ms INTEGER NOT NULL
);
