-- When a screen last asked for « Lire sur… » requests: only builds that can receive ask (ADR 0060). Adds a column.
ALTER TABLE sessions ADD COLUMN cast_seen_at_ms INTEGER;
