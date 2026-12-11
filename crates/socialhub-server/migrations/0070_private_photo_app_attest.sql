CREATE TABLE private_photo_attest_keys (
    key_id TEXT PRIMARY KEY,
    account_id VARCHAR(36) NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    device_hash TEXT NOT NULL,
    public_key BYTEA NOT NULL,
    assertion_counter BIGINT NOT NULL CHECK (assertion_counter > 0)
);

CREATE TABLE private_photo_attest_challenges (
    id VARCHAR(36) PRIMARY KEY,
    account_id VARCHAR(36) NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    device_hash TEXT NOT NULL,
    key_id TEXT NOT NULL,
    challenge TEXT NOT NULL,
    expires_at TIMESTAMPTZ NOT NULL
);
CREATE INDEX private_photo_attest_challenges_expiry ON private_photo_attest_challenges (expires_at);
