-- Whether the sender who asked for an answer got one (ADR 0055). Adds a column; drops nothing.
ALTER TABLE reports ADD COLUMN replied INTEGER NOT NULL DEFAULT 0;
