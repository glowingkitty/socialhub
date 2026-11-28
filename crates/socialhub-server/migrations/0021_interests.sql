-- Interests (docs/specs/interests.md). Public interests live in accounts.public_profile
-- (`interests: {ids, custom}`); private ones only inside the end-to-end encrypted private
-- profile, so the server has no table for them.

-- Results of the stateless custom-tag check: who, which kind, the SHA-256 of the normalized tag
-- and the outcome. The tag text is kept only for a rejected public tag (for appeals, like a
-- rejected public post); private tag text is never stored. Deleted with the account.
CREATE TABLE IF NOT EXISTS interest_checks (
    id VARCHAR(36) PRIMARY KEY,
    account_id VARCHAR(36) NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    kind VARCHAR(8) NOT NULL,           -- public | private
    tag_sha256 VARCHAR(64) NOT NULL,
    ok BOOLEAN NOT NULL,
    category VARCHAR(32) NOT NULL DEFAULT 'none',
    tag TEXT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_interest_checks_account ON interest_checks (account_id, created_at);

-- Curated interest ids on public events and spaces (at most five, checked against the catalog).
ALTER TABLE events ADD COLUMN IF NOT EXISTS interests TEXT[] NOT NULL DEFAULT '{}';
ALTER TABLE spaces ADD COLUMN IF NOT EXISTS interests TEXT[] NOT NULL DEFAULT '{}';
