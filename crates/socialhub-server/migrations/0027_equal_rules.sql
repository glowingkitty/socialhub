-- Equal rules for all posts (owner decisions, 30 Nov 2026; docs/specs/posting.md "Strikes",
-- "Reports", "Editing" and "Comments"):
-- - a report is checked at once and the reporter gets the answer; the result is kept per post
--   version so the same version always gets the same answer and at most one strike;
-- - a confirmed violation in a met or close-friends post is a strike too;
-- - authors appeal strikes and removals, reporters ask for a human review (DSA notifier
--   complaint); both go to the admin queue;
-- - posts can be edited (a new signed revision; `edited_at` is the "edited" mark).

-- The DSA reason the reporter chose (harassment, hate, violence, sexual, spam, other), the
-- post version the report judged, and the reporter's request for a human review.
ALTER TABLE reports ADD COLUMN IF NOT EXISTS category VARCHAR(16);
ALTER TABLE reports ADD COLUMN IF NOT EXISTS version_key VARCHAR(64);
ALTER TABLE reports ADD COLUMN IF NOT EXISTS review_requested_at TIMESTAMPTZ;
ALTER TABLE reports ADD COLUMN IF NOT EXISTS review_note TEXT;

-- One answer per post version. `version_key` is a keyed hash (HMAC with the server's identifier
-- key) of the post id, its revision and the digest of its signed body, so the row holds no
-- content and cannot be matched against a post without the server key. Only the outcome, the
-- category, the generic reason shown to people and the provider's score are kept.
CREATE TABLE IF NOT EXISTS post_version_checks (
    version_key VARCHAR(64) PRIMARY KEY,
    post_id VARCHAR(36) NOT NULL REFERENCES posts(id) ON DELETE CASCADE,
    -- removed | allowed | review
    result VARCHAR(16) NOT NULL,
    category VARCHAR(32) NOT NULL,
    reason TEXT NOT NULL,
    verdict JSONB NOT NULL,
    strike_id VARCHAR(36),
    -- Model calls made for this version (one; a person's decision makes none).
    calls INTEGER NOT NULL DEFAULT 0,
    checked_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_post_version_checks_post ON post_version_checks (post_id);

-- At most one strike per post version, however many reports arrive.
ALTER TABLE strikes ADD COLUMN IF NOT EXISTS version_key VARCHAR(64);
CREATE UNIQUE INDEX IF NOT EXISTS ux_strikes_version ON strikes (version_key) WHERE version_key IS NOT NULL;

-- Appeals by authors against a strike or a removal, for a person to decide.
CREATE TABLE IF NOT EXISTS appeals (
    id VARCHAR(36) PRIMARY KEY,
    account_id VARCHAR(36) NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    post_id VARCHAR(36) NOT NULL,
    strike_id VARCHAR(36),
    note TEXT NOT NULL DEFAULT '',
    -- open | upheld | rejected
    status VARCHAR(16) NOT NULL DEFAULT 'open',
    decision JSONB,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    decided_at TIMESTAMPTZ
);
CREATE INDEX IF NOT EXISTS ix_appeals_status ON appeals (status, created_at);
CREATE UNIQUE INDEX IF NOT EXISTS ux_appeals_open ON appeals (account_id, post_id) WHERE status = 'open';

-- Edited posts: when the current version was made (the "edited" mark).
ALTER TABLE posts ADD COLUMN IF NOT EXISTS edited_at TIMESTAMPTZ;

-- A third strike (or a CSAM match) suspends the account automatically, pending a person's
-- review: the suspension lasts until a person has looked at it (and at least until
-- `suspended_until`). Nothing deletes an account for moderation; only a person can.
ALTER TABLE account_restrictions ADD COLUMN IF NOT EXISTS review_required BOOLEAN NOT NULL DEFAULT false;
ALTER TABLE account_restrictions ADD COLUMN IF NOT EXISTS reviewed_at TIMESTAMPTZ;

-- Paid partnership label of a PUBLIC post (null: the author has not said). Met and
-- close-friends posts keep the label inside their encrypted body, so the server never sees it.
ALTER TABLE posts ADD COLUMN IF NOT EXISTS paid_partnership BOOLEAN;
