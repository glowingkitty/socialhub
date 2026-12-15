ALTER TABLE accounts ADD COLUMN recovery_prompt_shown boolean NOT NULL DEFAULT false;

CREATE INDEX ix_chat_messages_recovery_prompt
    ON chat_messages (sender_id, expires_at) WHERE kind = 'application';
