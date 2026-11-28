-- Chat reminders without content (docs/specs/chat-reminders.md).
-- The server never learns message text, names or notification wording. It keeps only:
--   * browser push subscriptions (the push service address and its public encryption keys),
--   * the reply reminder delay an account chose (no row: the default of 2 days; NULL: off),
--   * per chat, up to which message the account was last reminded or paused reminders,
--   * manual reminders as a due time and a random id; which chat a reminder is for stays in
--     the account's end-to-end encrypted records (purpose `chat_reminders`).
-- Numbered 0019: 0017 and 0018 are taken by open branches (minimize, profile verification).

CREATE TABLE IF NOT EXISTS push_subscriptions (
	id VARCHAR(36) PRIMARY KEY,               -- random, chosen by the device
	account_id VARCHAR(36) NOT NULL REFERENCES accounts (id),
	endpoint TEXT NOT NULL UNIQUE,
	p256dh TEXT NOT NULL,
	auth TEXT NOT NULL,
	created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
	last_sent_at TIMESTAMPTZ
);
CREATE INDEX IF NOT EXISTS ix_push_subscriptions_account ON push_subscriptions (account_id);

CREATE TABLE IF NOT EXISTS reply_reminder_settings (
	account_id VARCHAR(36) PRIMARY KEY REFERENCES accounts (id),
	delay_minutes INTEGER,                    -- NULL: reply reminders are off
	updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS reply_reminder_state (
	account_id VARCHAR(36) NOT NULL REFERENCES accounts (id),
	conversation_id VARCHAR(36) NOT NULL REFERENCES conversations (id),
	-- Reminded about everyone else's messages up to this sequence.
	notified_sequence INTEGER NOT NULL DEFAULT 0,
	-- Reminders paused (a manual reminder is set) up to this sequence.
	held_sequence INTEGER NOT NULL DEFAULT 0,
	PRIMARY KEY (account_id, conversation_id)
);

CREATE TABLE IF NOT EXISTS reminder_wakes (
	id VARCHAR(36) PRIMARY KEY,               -- random, chosen by the device
	account_id VARCHAR(36) NOT NULL REFERENCES accounts (id),
	due_at TIMESTAMPTZ NOT NULL,
	sent_at TIMESTAMPTZ
);
CREATE INDEX IF NOT EXISTS ix_reminder_wakes_due ON reminder_wakes (due_at) WHERE sent_at IS NULL;
CREATE INDEX IF NOT EXISTS ix_reminder_wakes_account ON reminder_wakes (account_id);

-- The VAPID signing key when `SOCIALHUB_VAPID_PRIVATE_KEY` is not configured (one row).
CREATE TABLE IF NOT EXISTS push_server_key (
	id SMALLINT PRIMARY KEY DEFAULT 1 CHECK (id = 1),
	private_key TEXT NOT NULL
);

-- "Has this account written since?" per chat.
CREATE INDEX IF NOT EXISTS ix_chat_messages_reply ON chat_messages (conversation_id, sender_id, sequence);
