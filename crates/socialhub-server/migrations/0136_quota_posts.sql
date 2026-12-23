-- New plan limits (docs/specs/subscriptions.md, owner decisions 23 Dec 2026). New root posts now
-- count in their own daily `posts` metric, public and private together; `public_posts` and
-- `private_posts` keep their names but count replies (comments) only. Row updates only.
--
-- So nobody loses allowance in the running periods, the root posts already counted in
-- `public_posts` / `private_posts` are taken out of the current month and day rows, and today's
-- `posts` row gets today's root posts (UTC day, like the quota day):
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
  AND p.created_at >= (((now() AT TIME ZONE 'UTC')::date)::timestamp AT TIME ZONE 'UTC')
GROUP BY p.author_id
ON CONFLICT (account_id, metric, period, period_start)
DO UPDATE SET used = GREATEST(quota_usage.used, EXCLUDED.used);

DELETE FROM quota_usage WHERE metric IN ('videos', 'video_minutes');
