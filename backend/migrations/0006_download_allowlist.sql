-- Extensions whose streams the iPhone and iPad app may save for offline viewing (ADR 0037). Adds a table; drops nothing.
CREATE TABLE IF NOT EXISTS download_allowlist (
    prefix TEXT PRIMARY KEY, -- extension URL prefix, https, without a trailing slash or /manifest.json
    added_at_ms INTEGER NOT NULL
);
-- The Creative Commons demo extension (Blender Foundation open movies).
INSERT OR IGNORE INTO download_allowlist (prefix, added_at_ms) VALUES ('https://plaid-tv.pages.dev/demo', 0);
