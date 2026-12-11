CREATE TABLE scheduled_messages (
    id VARCHAR(36) PRIMARY KEY,
    chat_id VARCHAR(36) NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
    sender_id VARCHAR(36) NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    due_at TIMESTAMPTZ NOT NULL,
    created_at TIMESTAMPTZ NOT NULL,
    expires_at TIMESTAMPTZ NOT NULL,
    next_attempt_at TIMESTAMPTZ NOT NULL,
    revision INTEGER NOT NULL,
    status TEXT NOT NULL DEFAULT 'scheduled'
        CHECK (status IN ('scheduled', 'waiting_for_sender', 'sent', 'sent_late', 'cancelled', 'failed')),
    request JSONB,
    sender_copy JSONB,
    device_bound BOOLEAN NOT NULL,
    needs_refresh BOOLEAN NOT NULL DEFAULT false,
    message_id VARCHAR(36),
    write_hash TEXT NOT NULL
);
CREATE INDEX scheduled_messages_due ON scheduled_messages(next_attempt_at)
    WHERE status = 'scheduled';
CREATE INDEX scheduled_messages_by_sender ON scheduled_messages(sender_id, created_at);
CREATE INDEX scheduled_messages_by_chat ON scheduled_messages(chat_id, created_at);
CREATE INDEX scheduled_messages_expiry ON scheduled_messages(expires_at);

ALTER TABLE chat_messages ADD COLUMN scheduled BOOLEAN NOT NULL DEFAULT false;
ALTER TABLE conversations ADD COLUMN messages_per_minute SMALLINT
    CHECK (messages_per_minute BETWEEN 1 AND 60);
