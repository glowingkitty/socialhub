-- Protect people from threats and hate (owner, 1 Jan 2027; docs/specs/posting.md "Freeze",
-- "Public posting after one meeting").

-- When the account earned public posting: it connected once by a scanned code with someone who
-- has or had a plan. Kept for good, so a later disconnect does not take it away.
ALTER TABLE accounts ADD COLUMN IF NOT EXISTS public_unlocked_at TIMESTAMPTZ;
-- Accounts that already published something public keep the right.
UPDATE accounts a SET public_unlocked_at = now()
 WHERE public_unlocked_at IS NULL
   AND EXISTS (SELECT 1 FROM posts p WHERE p.author_id = a.id AND p.visibility = 'public'
                 AND p.parent_id IS NULL
                 AND p.status NOT IN ('pending_moderation', 'awaiting_paid_answer', 'held', 'scheduled', 'blocked'));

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
