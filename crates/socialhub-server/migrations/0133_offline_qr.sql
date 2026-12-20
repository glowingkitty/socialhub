-- Offline in-person QR (docs/specs/offline-qr.md): each device registers a QR signing key once;
-- codes are made on the device and checked here at redemption.
CREATE TABLE qr_signing_keys (
    key_id VARCHAR(36) PRIMARY KEY,
    account_id VARCHAR(36) NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    -- account_devices.id of the device that made it; NULL for guests (the account is the device).
    device_id VARCHAR(36),
    public_key TEXT NOT NULL,
    tag_secret BYTEA NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    expires_at TIMESTAMPTZ NOT NULL,
    revoked_at TIMESTAMPTZ
);
CREATE INDEX qr_signing_keys_account ON qr_signing_keys (account_id);
CREATE INDEX qr_signing_keys_device ON qr_signing_keys (device_id);
CREATE INDEX qr_signing_keys_active ON qr_signing_keys (expires_at) WHERE revoked_at IS NULL;

-- One row per redeemed code (key id + nonce) until its window has passed: replays and uses.
CREATE TABLE qr_redemptions (
    key_id VARCHAR(36) NOT NULL REFERENCES qr_signing_keys(key_id) ON DELETE CASCADE,
    nonce VARCHAR(24) NOT NULL,
    issuer_id VARCHAR(36) NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    code_expires_at BIGINT NOT NULL,
    one_use BOOLEAN NOT NULL,
    uses INTEGER NOT NULL DEFAULT 0,
    PRIMARY KEY (key_id, nonce)
);
CREATE INDEX qr_redemptions_expiry ON qr_redemptions (code_expires_at);

-- A scan ticket comes from either kind of code.
ALTER TABLE connection_scan_tickets DROP CONSTRAINT IF EXISTS connection_scan_tickets_issuer_id_code_expires_at_fkey;
ALTER TABLE connection_scan_tickets ADD COLUMN qr_key_id VARCHAR(36);
ALTER TABLE connection_scan_tickets ADD COLUMN qr_nonce VARCHAR(24);
ALTER TABLE connection_scan_tickets ADD FOREIGN KEY (qr_key_id, qr_nonce)
    REFERENCES qr_redemptions(key_id, nonce) ON DELETE CASCADE;
