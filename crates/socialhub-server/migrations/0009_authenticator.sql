CREATE TABLE account_authenticators (
    account_id VARCHAR(36) PRIMARY KEY REFERENCES accounts(id) ON DELETE CASCADE,
    secret BYTEA,
    pending BYTEA,
    pending_expires TIMESTAMPTZ,
    last_step BIGINT NOT NULL DEFAULT -1
);
