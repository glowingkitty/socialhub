-- New plan limits (docs/specs/subscriptions.md, owner decisions 23 Dec 2026). New root posts now
-- count in their own daily `posts` metric, public and private together; `public_posts` and
-- `private_posts` keep their names but count replies (comments) only. Row updates only.
--
-- So nobody loses allowance in the running periods, the root posts already counted in
-- `public_posts` / `private_posts` are taken out of the current month and day rows, and today's
-- `posts` row gets today's root posts (UTC day, like the quota day). Scheduled posts still
-- waiting are left out here: they took their go-out day and month (0136), converted below.
-- - The current month row is the account's newest month row (subscribers count months from their
--   billing anchor, so its start is not always the 1st); older rows are finished months and stay.
-- - Root posts are counted whatever their status (a deleted or blocked post was charged too) and
--   by their visibility now; a post made public later was charged then as well. Results are
--   clamped at 0, so a rare mismatch (an anchor's time of day, an audience change) can only give
--   a little allowance back, never take any.
-- - `public_media` stays as it is: its old rows counted photos only, and adding past videos at
--   5 units each now could put someone over this month's allowance at once.
-- - The `videos` and `video_minutes` rows are no longer read; they are removed. Prepaid video
--   checks (`quota_prepaid`, metric `videos`) stay: such a video takes its public units when it
--   is posted, like any video now.
WITH current_rows AS (
    SELECT u.account_id, u.metric, u.period, u.period_start
    FROM quota_usage u
    WHERE u.metric IN ('public_posts', 'private_posts')
      AND (
        (u.period = 'd' AND u.period_start = (now() AT TIME ZONE 'UTC')::date)
        OR (
          u.period = 'm'
          AND u.period_start > (now() AT TIME ZONE 'UTC')::date - 32
          AND u.period_start = (
            SELECT max(o.period_start) FROM quota_usage o
            WHERE o.account_id = u.account_id AND o.metric = u.metric AND o.period = 'm'
          )
        )
      )
),
roots AS (
    SELECT c.account_id, c.metric, c.period, c.period_start, count(p.id) AS n
    FROM current_rows c
    JOIN posts p
      ON p.author_id = c.account_id
     AND p.kind = 'post'
     AND p.parent_id IS NULL
     AND p.status <> 'scheduled'
     AND p.created_at >= (c.period_start::timestamp AT TIME ZONE 'UTC')
     AND (p.visibility = 'public') = (c.metric = 'public_posts')
    GROUP BY c.account_id, c.metric, c.period, c.period_start
)
UPDATE quota_usage u
SET used = GREATEST(0, u.used - r.n)
FROM roots r
WHERE u.account_id = r.account_id
  AND u.metric = r.metric
  AND u.period = r.period
  AND u.period_start = r.period_start;

INSERT INTO quota_usage (account_id, metric, period, period_start, used)
SELECT p.author_id, 'posts', 'd', (now() AT TIME ZONE 'UTC')::date, count(*)
FROM posts p
JOIN accounts a ON a.id = p.author_id
WHERE p.kind = 'post'
  AND p.parent_id IS NULL
  AND p.status <> 'scheduled'
  AND p.created_at >= (((now() AT TIME ZONE 'UTC')::date)::timestamp AT TIME ZONE 'UTC')
GROUP BY p.author_id
ON CONFLICT (account_id, metric, period, period_start)
DO UPDATE SET used = GREATEST(quota_usage.used, EXCLUDED.used);

DELETE FROM quota_usage WHERE metric IN ('videos', 'video_minutes');

-- Scheduled posts still waiting took their go-out day and month as `public_posts` /
-- `private_posts` (0136). Those names now count replies: move what each root post took to
-- `posts`, so its day keeps the post and moving or deleting it gives back the right count.
WITH moved AS (
    SELECT c.post_id, c.account_id, c.metric, c.period, c.period_start, c.amount
    FROM scheduled_post_charges c
    JOIN posts p ON p.id = c.post_id
    WHERE c.metric IN ('public_posts', 'private_posts') AND p.parent_id IS NULL
),
taken_back AS (
    UPDATE quota_usage u
    SET used = GREATEST(0, u.used - m.amount)
    FROM moved m
    WHERE u.account_id = m.account_id AND u.metric = m.metric
      AND u.period = m.period AND u.period_start = m.period_start
    RETURNING u.account_id
)
INSERT INTO quota_usage (account_id, metric, period, period_start, used)
SELECT account_id, 'posts', period, period_start, sum(amount)
FROM moved
GROUP BY account_id, period, period_start
ON CONFLICT (account_id, metric, period, period_start)
DO UPDATE SET used = quota_usage.used + EXCLUDED.used;

UPDATE scheduled_post_charges c
SET metric = 'posts'
FROM posts p
WHERE p.id = c.post_id AND c.metric IN ('public_posts', 'private_posts') AND p.parent_id IS NULL;

DELETE FROM scheduled_post_charges WHERE metric IN ('videos', 'video_minutes');
