-- « Lire sur… »: the receiving screen says whether playback started or failed, so the phone knows (ADR 0084).
-- Adds columns; drops nothing.
ALTER TABLE cast_requests ADD COLUMN outcome TEXT; -- 'started' | 'failed'; NULL: not reported (yet, or an older build)
ALTER TABLE cast_requests ADD COLUMN outcome_message TEXT;
