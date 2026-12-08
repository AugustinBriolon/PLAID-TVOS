-- Which build each device runs and which host it calls (ADR 0078). Adds columns; NULL app_version = a build from
-- before the header, the old host = a build from before plaidtv.com (ADR 0077).
ALTER TABLE sessions ADD COLUMN app_version TEXT;
ALTER TABLE sessions ADD COLUMN api_host TEXT;
