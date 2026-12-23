-- Scheduled posts count for the day and month they go out (owner, 23 Dec 2026). What each one
-- took from the quota of that day and month, so moving or deleting it gives it back. Add-only.
CREATE TABLE IF NOT EXISTS scheduled_post_charges (
    post_id TEXT NOT NULL REFERENCES posts (id) ON DELETE CASCADE,
    account_id TEXT NOT NULL,
    metric TEXT NOT NULL,
    period TEXT NOT NULL,
    period_start DATE NOT NULL,
    amount BIGINT NOT NULL,
    PRIMARY KEY (post_id, metric, period)
);
CREATE INDEX IF NOT EXISTS scheduled_post_charges_by_account ON scheduled_post_charges(account_id);
