-- Launch measurements (ADR 0038): sales, web checkouts started, devices signed out by a plan limit. Adds a table; drops nothing.
CREATE TABLE IF NOT EXISTS events (
    name TEXT NOT NULL, -- sale | checkout_started | limit_kick
    account_id TEXT,
    detail TEXT, -- JSON, never an e-mail address
    at_ms INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS events_by_name_time ON events (name, at_ms);
