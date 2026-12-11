-- Keep retry and quota metadata independent of ciphertext. The trigger also covers old
-- server binaries writing during a rolling upgrade. No packet or epoch keys go in this log.
CREATE TABLE chat_send_log (
    id VARCHAR(36) PRIMARY KEY,
    conversation_id VARCHAR(36) NOT NULL REFERENCES conversations (id) ON DELETE CASCADE,
    sender_id VARCHAR(36) NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
    kind VARCHAR(16) NOT NULL,
    sequence INTEGER NOT NULL,
    request_hash VARCHAR(64) NOT NULL,
    created_at TIMESTAMPTZ NOT NULL
);
CREATE INDEX ix_chat_send_log_sender_day ON chat_send_log (sender_id, created_at)
    WHERE kind = 'application';
CREATE INDEX ix_chat_send_log_created ON chat_send_log (created_at);
CREATE INDEX ix_chat_send_log_conversation ON chat_send_log (conversation_id);

CREATE FUNCTION log_chat_send() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO chat_send_log (id, conversation_id, sender_id, kind, sequence, request_hash, created_at)
    VALUES (NEW.id, NEW.conversation_id, NEW.sender_id, NEW.kind, NEW.sequence, NEW.request_hash, NEW.created_at);
    RETURN NEW;
END;
$$;

CREATE TRIGGER log_chat_send AFTER INSERT ON chat_messages
FOR EACH ROW EXECUTE FUNCTION log_chat_send();

INSERT INTO chat_send_log (id, conversation_id, sender_id, kind, sequence, request_hash, created_at)
SELECT id, conversation_id, sender_id, kind, sequence, request_hash, created_at
FROM chat_messages;
