-- Strikes for public posts the automatic check blocked (docs/specs/posting.md "Strikes").
-- Each strike counts for 30 days. Met and close-friends posts never create strikes.
CREATE TABLE IF NOT EXISTS strikes (
    id VARCHAR(36) PRIMARY KEY,
    account_id VARCHAR(36) NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    post_id VARCHAR(36),
    category VARCHAR(32) NOT NULL,
    reason TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL,
    expires_at TIMESTAMPTZ NOT NULL,
    -- Set when a person upholds an appeal; a revoked strike no longer counts.
    revoked_at TIMESTAMPTZ,
    revoked_note TEXT
);
CREATE INDEX IF NOT EXISTS ix_strikes_account ON strikes (account_id, expires_at);

-- Restrictions that follow from strikes: no public posts until `public_posts_until`, and a
-- suspension (no posting of any kind, no new connection requests) until `suspended_until`.
CREATE TABLE IF NOT EXISTS account_restrictions (
    account_id VARCHAR(36) PRIMARY KEY REFERENCES accounts(id) ON DELETE CASCADE,
    public_posts_until TIMESTAMPTZ,
    suspended_until TIMESTAMPTZ,
    note TEXT NOT NULL DEFAULT '',
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Public posts the automatic check rejected. They are never published and leave the posts
-- table; this admin-only record keeps the content, its media and the model's verdict for
-- review of false positives. Retention: `moderation.rejected_retention_days` (default 90), or
-- longer while a strike or suspension it caused is active.
CREATE TABLE IF NOT EXISTS rejected_posts (
    id VARCHAR(36) PRIMARY KEY,
    account_id VARCHAR(36) NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    header JSONB NOT NULL,
    payload JSONB NOT NULL,
    object_refs TEXT[] NOT NULL DEFAULT '{}',
    verdict JSONB NOT NULL,
    category VARCHAR(32) NOT NULL,
    created_at TIMESTAMPTZ NOT NULL,
    rejected_at TIMESTAMPTZ NOT NULL
);
CREATE INDEX IF NOT EXISTS ix_rejected_posts_account ON rejected_posts (account_id, rejected_at);
