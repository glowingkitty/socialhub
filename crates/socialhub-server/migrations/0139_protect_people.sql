-- Protect people from threats and hate (owner, 1 Jan 2027; docs/specs/posting.md "Freeze").

-- A verified threat freezes the account at once, until a person lifts it. One row per freeze;
-- the person can ask once per freeze for a human review (an appeal with this freeze's id).
CREATE TABLE IF NOT EXISTS account_freezes (
    id VARCHAR(36) PRIMARY KEY,
    account_id VARCHAR(36) NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
    category VARCHAR(32) NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    lifted_at TIMESTAMPTZ
);
-- At most one open freeze per account; further threats join it.
CREATE UNIQUE INDEX IF NOT EXISTS ux_account_freezes_open ON account_freezes (account_id) WHERE lifted_at IS NULL;

-- The strikes that belong to a freeze: lifting it removes them.
ALTER TABLE strikes ADD COLUMN IF NOT EXISTS freeze_id VARCHAR(36);
ALTER TABLE appeals ADD COLUMN IF NOT EXISTS freeze_id VARCHAR(36);
CREATE UNIQUE INDEX IF NOT EXISTS ux_appeals_freeze ON appeals (freeze_id) WHERE freeze_id IS NOT NULL;
