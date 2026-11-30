-- Lenient pre-publication rejections, private strikes and author notices (owner decisions,
-- 30 Nov 2026; docs/specs/posting.md "Strikes"):
-- - a public post, comment, edit or interest tag the check rejects before anyone sees it is a
--   rejected ATTEMPT. One attempt gives no strike; three within 7 days give one strike (and the
--   count goes on: attempts 4–6 give the second). A credible threat of violence (`threat`)
--   gives a strike at once. Known CSAM is unchanged (immediate suspension).
-- - a published or reported post that breaks the guidelines gives a strike at once, and the
--   author gets an email, a web push and an in-app notice that link to the hidden post.

-- Where a strike came from: `attempt` (rejected before publishing), `tag` (a rejected public
-- interest tag, also an attempt) or `report` (a confirmed report of a published post).
ALTER TABLE strikes ADD COLUMN IF NOT EXISTS source VARCHAR(16);
UPDATE strikes SET source = CASE
    WHEN version_key IS NOT NULL THEN 'report'
    WHEN post_id IS NULL THEN 'tag'
    ELSE 'attempt' END
WHERE source IS NULL;

-- Rejected attempts, minimal: account, time and category (the content stays in the admin-only
-- `rejected_posts` record under its own retention). `post_id` is the attempted post's opaque id
-- (null for an interest tag) so an upheld appeal stops it counting; `strike_id` is the strike
-- this attempt counted towards (null: not counted yet). Kept 30 days.
CREATE TABLE IF NOT EXISTS rejected_attempts (
    id VARCHAR(36) PRIMARY KEY,
    account_id VARCHAR(36) NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    post_id VARCHAR(36),
    category VARCHAR(32) NOT NULL,
    created_at TIMESTAMPTZ NOT NULL,
    strike_id VARCHAR(36)
);
CREATE INDEX IF NOT EXISTS ix_rejected_attempts_account ON rejected_attempts (account_id, created_at);

-- Every earlier attempt strike stands for one attempt that already counted (the old rule gave
-- each its own strike); `moderation reevaluate-attempt-strikes` re-applies the new rule.
INSERT INTO rejected_attempts(id, account_id, post_id, category, created_at, strike_id)
SELECT gen_random_uuid()::text, t.account_id, t.post_id, t.category, t.created_at, t.id
FROM strikes t
WHERE t.source IN ('attempt', 'tag')
  AND NOT EXISTS (SELECT 1 FROM rejected_attempts r WHERE r.strike_id = t.id);

-- What the author is told when a published or reported post or comment is hidden: no content
-- and never who reported it, only the category and the post it is about. Shown in the app until
-- seen, kept 90 days.
CREATE TABLE IF NOT EXISTS moderation_notices (
    id VARCHAR(36) PRIMARY KEY,
    account_id VARCHAR(36) NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    -- post_hidden | comment_hidden
    kind VARCHAR(16) NOT NULL,
    post_id VARCHAR(36) NOT NULL,
    -- The comment's post (comments only).
    root_id VARCHAR(36),
    strike_id VARCHAR(36),
    category VARCHAR(32) NOT NULL,
    reason TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    seen_at TIMESTAMPTZ,
    emailed_at TIMESTAMPTZ,
    pushed_at TIMESTAMPTZ
);
CREATE INDEX IF NOT EXISTS ix_moderation_notices_account ON moderation_notices (account_id, created_at);
