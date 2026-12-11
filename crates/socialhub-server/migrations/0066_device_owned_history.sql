-- Device-owned chat history (docs/handovers/2026-12-11-device-owned-chat-history.md).
-- The server becomes a relay: each packet is delivered to a snapshot of eligible devices and
-- acknowledged once a device stored it durably. Nothing here holds plaintext or key material.

-- 1. Ciphertext-free metadata outlives the packet: chat visibility after a deletion, clear
--    cutoffs and reply reminders read the send log instead of chat_messages, so an early
--    relay deletion changes none of them. `expires_at` is the ordinary window (30 days or a
--    disappearing timer), never the early-deletion time.
ALTER TABLE chat_send_log ADD COLUMN IF NOT EXISTS destination_id VARCHAR(36);
ALTER TABLE chat_send_log ADD COLUMN IF NOT EXISTS expires_at TIMESTAMPTZ;
UPDATE chat_send_log l SET destination_id = m.destination_id, expires_at = m.expires_at
FROM chat_messages m WHERE m.id = l.id;
UPDATE chat_send_log SET expires_at = created_at + interval '30 days' WHERE expires_at IS NULL;
ALTER TABLE chat_send_log ALTER COLUMN expires_at SET DEFAULT now() + interval '30 days';
ALTER TABLE chat_send_log ALTER COLUMN expires_at SET NOT NULL;
CREATE INDEX IF NOT EXISTS ix_chat_send_log_conversation_sequence
    ON chat_send_log (conversation_id, sequence);

CREATE OR REPLACE FUNCTION log_chat_send() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO chat_send_log (id, conversation_id, sender_id, kind, sequence, request_hash,
                               created_at, destination_id, expires_at)
    VALUES (NEW.id, NEW.conversation_id, NEW.sender_id, NEW.kind, NEW.sequence, NEW.request_hash,
            NEW.created_at, NEW.destination_id, NEW.expires_at);
    RETURN NEW;
END;
$$;

-- 2. Per-device deliveries, snapshotted when the server accepts a packet. Rows written before
--    this migration have no snapshot: they stay on the legacy path (readable until their
--    ordinary expiry, never deleted early). `device_id` is the MLS device id the account pinned
--    for a signed-in session (account_devices.mls_device_id; a guest's device is its account).
CREATE TABLE IF NOT EXISTS chat_deliveries (
    message_id VARCHAR(36) NOT NULL REFERENCES chat_messages (id) ON DELETE CASCADE,
    account_id VARCHAR(36) NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
    device_id VARCHAR(36) NOT NULL,
    -- Copy of the device's platform when the delivery was acknowledged: only a native copy
    -- (or a user-owned backup) may end the server's copy early; a browser can be evicted.
    durable VARCHAR(16),
    acked_at TIMESTAMPTZ,
    PRIMARY KEY (message_id, account_id, device_id)
);
CREATE INDEX IF NOT EXISTS ix_chat_deliveries_pending
    ON chat_deliveries (account_id, device_id) WHERE acked_at IS NULL;

-- 3. When an account last made a backup it owns (a saved local file the user confirmed, or the
--    current cloud backup). Messages created before it are covered for early relay deletion.
CREATE TABLE IF NOT EXISTS chat_backup_coverage (
    account_id VARCHAR(36) PRIMARY KEY REFERENCES accounts (id) ON DELETE CASCADE,
    covered_through TIMESTAMPTZ NOT NULL,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 4. Chunked, digest-checked encrypted blobs: cloud backups and new-device history transfers.
--    The server sees sizes and digests of ciphertext only. A blob is `pending` until every
--    chunk arrived, then `ready`; a cloud backup becomes `current` when published and
--    `retired` (objects deleted by the worker) when replaced or abandoned.
CREATE TABLE IF NOT EXISTS chat_blobs (
    id VARCHAR(36) PRIMARY KEY,
    owner_id VARCHAR(36) NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
    purpose VARCHAR(16) NOT NULL,            -- backup | transfer
    size BIGINT NOT NULL,
    chunk_size INTEGER NOT NULL,
    digest VARCHAR(64) NOT NULL,             -- SHA-256 of the whole ciphertext
    chunk_digests TEXT[] NOT NULL,
    with_media BOOLEAN NOT NULL DEFAULT false,
    status VARCHAR(16) NOT NULL DEFAULT 'pending',
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    expires_at TIMESTAMPTZ NOT NULL
);
CREATE INDEX IF NOT EXISTS ix_chat_blobs_owner ON chat_blobs (owner_id, purpose, status);
CREATE INDEX IF NOT EXISTS ix_chat_blobs_expires ON chat_blobs (expires_at);
CREATE TABLE IF NOT EXISTS chat_blob_chunks (
    blob_id VARCHAR(36) NOT NULL REFERENCES chat_blobs (id) ON DELETE CASCADE,
    chunk INTEGER NOT NULL,
    PRIMARY KEY (blob_id, chunk)
);

-- The account's current cloud backup. Published only after its blob is complete.
CREATE TABLE IF NOT EXISTS chat_backups (
    account_id VARCHAR(36) PRIMARY KEY REFERENCES accounts (id) ON DELETE CASCADE,
    blob_id VARCHAR(36) NOT NULL REFERENCES chat_blobs (id),
    covered_through TIMESTAMPTZ NOT NULL,
    published_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 5. New-device history transfers: requested by the new device (signed, with its ephemeral
--    public key), approved on a specific signed-in device, downloaded only by the requester.
CREATE TABLE IF NOT EXISTS history_transfers (
    id VARCHAR(36) PRIMARY KEY,
    account_id VARCHAR(36) NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
    to_device VARCHAR(36) NOT NULL,          -- requester's pinned MLS device id
    platform VARCHAR(24) NOT NULL,
    request JSONB NOT NULL,                  -- signed {purpose, account_id, transfer_id, device_id, public_key, created_at}
    from_device VARCHAR(36),
    offer JSONB,                             -- signed {purpose, transfer_id, blob_id, grant, ...}
    blob_id VARCHAR(36) REFERENCES chat_blobs (id) ON DELETE SET NULL,
    status VARCHAR(16) NOT NULL DEFAULT 'requested', -- requested | approved | declined | complete
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    expires_at TIMESTAMPTZ NOT NULL
);
CREATE INDEX IF NOT EXISTS ix_history_transfers_account ON history_transfers (account_id, status);
