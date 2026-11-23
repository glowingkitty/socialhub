ALTER TABLE accounts ALTER COLUMN email DROP NOT NULL;
ALTER TABLE accounts ALTER COLUMN username DROP NOT NULL;
ALTER TABLE accounts ALTER COLUMN bundle DROP NOT NULL;
ALTER TABLE accounts ADD COLUMN device_origin BOOLEAN NOT NULL DEFAULT false;
ALTER TABLE accounts ADD CONSTRAINT account_identity_kind CHECK (
    (email IS NOT NULL AND username IS NOT NULL AND bundle IS NOT NULL)
    OR (device_origin AND email IS NULL AND username IS NULL AND bundle IS NULL AND plan = 'free')
);

CREATE TABLE connection_codes (
    issuer_id VARCHAR(36) NOT NULL REFERENCES accounts(id),
    expires_at BIGINT NOT NULL,
    secret VARCHAR(64) NOT NULL,
    one_use BOOLEAN NOT NULL,
    uses INTEGER NOT NULL DEFAULT 0,
    PRIMARY KEY (issuer_id, expires_at)
);
CREATE INDEX connection_codes_expiry ON connection_codes (expires_at);

ALTER TABLE connection_requests ADD COLUMN code_expires_at BIGINT;
CREATE UNIQUE INDEX connection_scan_once
    ON connection_requests (sender_id, recipient_id, code_expires_at)
    WHERE code_expires_at IS NOT NULL;

CREATE TABLE anonymous_daily_usage (
    device_id VARCHAR(36) NOT NULL REFERENCES accounts(id),
    day DATE NOT NULL,
    connections INTEGER NOT NULL DEFAULT 0,
    profile_views INTEGER NOT NULL DEFAULT 0,
    PRIMARY KEY (device_id, day)
);
CREATE UNIQUE INDEX connection_scan_pending_pair
    ON connection_requests (sender_id, recipient_id)
    WHERE code_expires_at IS NOT NULL AND state = 'pending';
