-- Bug reports, ideas and crash reports sent from the apps and the support page (ADR 0055). Adds a table; drops nothing.
CREATE TABLE IF NOT EXISTS reports (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    kind TEXT NOT NULL, -- bug | idea | crash
    message TEXT NOT NULL,
    detail TEXT, -- JSON: platform, appVersion, device, os, and a crash's frames; never an e-mail address
    account_id TEXT REFERENCES accounts(id) ON DELETE SET NULL,
    contact TEXT, -- e-mail typed by a signed-out sender who wants an answer
    wants_reply INTEGER NOT NULL DEFAULT 0,
    sender TEXT NOT NULL, -- account id or hashed IP address: only for the rate limit
    status TEXT NOT NULL DEFAULT 'new', -- new | doing | done
    at_ms INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS reports_by_time ON reports (at_ms);
CREATE INDEX IF NOT EXISTS reports_by_sender ON reports (sender, at_ms);
