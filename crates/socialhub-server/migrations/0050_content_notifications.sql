-- Content notifications (docs/specs/push-notifications.md "Content notifications"): pushes for
-- messages, calls, likes and comments whose text is sealed on the sender's device to each
-- recipient device. The server keeps each device's public notification key, which device an
-- APNs token or browser subscription belongs to, the account's switches and chat mutes, and
-- for grouped likes only the count and the latest sealed preview until the next push.

-- One X25519 public key per device (the private key never leaves the device).
CREATE TABLE IF NOT EXISTS notification_keys (
	device_id VARCHAR(36) PRIMARY KEY,
	account_id VARCHAR(36) NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
	public_key VARCHAR(64) NOT NULL,
	created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_notification_keys_account ON notification_keys (account_id);

-- Which device registered a token or subscription, so each push carries that device's preview.
ALTER TABLE alert_tokens ADD COLUMN IF NOT EXISTS device_id VARCHAR(36);
ALTER TABLE voip_tokens ADD COLUMN IF NOT EXISTS device_id VARCHAR(36);
ALTER TABLE push_subscriptions ADD COLUMN IF NOT EXISTS device_id VARCHAR(36);

-- Per-type switches; no row means all on.
CREATE TABLE IF NOT EXISTS notification_settings (
	account_id VARCHAR(36) PRIMARY KEY REFERENCES accounts (id) ON DELETE CASCADE,
	messages BOOLEAN NOT NULL DEFAULT true,
	groups BOOLEAN NOT NULL DEFAULT true,
	calls BOOLEAN NOT NULL DEFAULT true,
	likes BOOLEAN NOT NULL DEFAULT true,
	comments BOOLEAN NOT NULL DEFAULT true,
	updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Muted chats, shared by all the account's devices. `until` NULL means "always".
CREATE TABLE IF NOT EXISTS chat_mutes (
	account_id VARCHAR(36) NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
	conversation_id VARCHAR(36) NOT NULL REFERENCES conversations (id) ON DELETE CASCADE,
	until TIMESTAMPTZ,
	PRIMARY KEY (account_id, conversation_id)
);

-- Grouped likes: the first like on a post pushes at once; likes in the following window are
-- counted and one push follows when it ends. `previews` holds the latest liker's sealed
-- previews (opaque to the server) only until that push.
CREATE TABLE IF NOT EXISTS like_pushes (
	post_id TEXT PRIMARY KEY REFERENCES posts (id) ON DELETE CASCADE,
	author_id VARCHAR(36) NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
	last_push_at TIMESTAMPTZ NOT NULL,
	pending INTEGER NOT NULL DEFAULT 0,
	previews JSONB
);
CREATE INDEX IF NOT EXISTS ix_like_pushes_due ON like_pushes (last_push_at) WHERE pending > 0;

-- A ringing call's sealed previews, kept only until it is answered, ends or its missed-call
-- push went out.
ALTER TABLE calls ADD COLUMN IF NOT EXISTS push_previews JSONB;
