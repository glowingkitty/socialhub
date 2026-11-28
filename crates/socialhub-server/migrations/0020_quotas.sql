-- Posting quotas per plan and the launch promo (docs/specs/subscriptions.md).

-- Usage per account, quota and period: `m` rows start on the first day of a UTC month, `d` rows
-- on a UTC day. Counted when a post or upload is accepted; deleting a post does not give it back.
-- The worker drops rows older than two months.
CREATE TABLE IF NOT EXISTS quota_usage (
    account_id VARCHAR(36) NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
    metric VARCHAR(24) NOT NULL,
    period CHAR(1) NOT NULL,
    period_start DATE NOT NULL,
    used BIGINT NOT NULL DEFAULT 0,
    PRIMARY KEY (account_id, metric, period, period_start)
);
CREATE INDEX IF NOT EXISTS ix_quota_usage_period ON quota_usage (period_start);

-- Launch promo: only the account, when it was granted and when it ends. No email or other
-- personal data; the row goes with the account.
CREATE TABLE IF NOT EXISTS promo_grants (
    account_id VARCHAR(36) PRIMARY KEY REFERENCES accounts (id) ON DELETE CASCADE,
    granted_at TIMESTAMPTZ NOT NULL,
    expires_at TIMESTAMPTZ NOT NULL
);

-- How many promo grants were ever handed out (never decremented, so deleting an account and
-- signing up again cannot raise the total above the configured number of slots).
CREATE TABLE IF NOT EXISTS promo_counters (
    name VARCHAR(32) PRIMARY KEY,
    granted INTEGER NOT NULL DEFAULT 0
);
INSERT INTO promo_counters (name, granted) VALUES ('launch', 0) ON CONFLICT DO NOTHING;
