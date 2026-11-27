-- ADR 0066. Run before deploying the Worker that reads these columns. Adds columns only.
-- Why a session ended: 'limit' when a new sign-in pushed it out of the plan's device limit, null otherwise.
ALTER TABLE sessions ADD COLUMN revoked_reason TEXT;
-- Secret a build that asks for it must present when it polls its pairing code.
ALTER TABLE pairing_codes ADD COLUMN poll_secret TEXT;
