-- Public People directory and message requests (docs/specs/message-requests.md).

-- Discovery settings: listed in the public People directory (default yes) and whether people
-- one hasn't met may send message requests (default yes).
ALTER TABLE accounts ADD COLUMN IF NOT EXISTS discovery_listed BOOLEAN NOT NULL DEFAULT true;
ALTER TABLE accounts ADD COLUMN IF NOT EXISTS message_requests_open BOOLEAN NOT NULL DEFAULT true;

-- A first message from someone the recipient hasn't met. `message` is sealed to the recipient's
-- receiving key, `sender_copy` to the sender's own; the server never sees the text. One row per
-- sender and recipient, ever: a declined request is not sent again.
CREATE TABLE IF NOT EXISTS message_requests (
	id VARCHAR(36) PRIMARY KEY,
	sender_id VARCHAR(36) NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
	recipient_id VARCHAR(36) NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
	state VARCHAR(12) NOT NULL DEFAULT 'pending',
	message JSON NOT NULL,
	sender_copy JSON NOT NULL,
	chat_id VARCHAR(36),
	created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
	decided_at TIMESTAMPTZ,
	UNIQUE (sender_id, recipient_id)
);
CREATE INDEX IF NOT EXISTS ix_message_requests_recipient ON message_requests (recipient_id, state);

-- Server-side blocks: the blocked person can't send message requests and neither sees the other
-- in the directory. Only the pair of ids.
CREATE TABLE IF NOT EXISTS account_blocks (
	blocker_id VARCHAR(36) NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
	blocked_id VARCHAR(36) NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
	created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
	PRIMARY KEY (blocker_id, blocked_id)
);
CREATE INDEX IF NOT EXISTS ix_account_blocks_blocked ON account_blocks (blocked_id);

-- Email notifications for new message requests (only without a native app; default on).
ALTER TABLE email_settings ADD COLUMN IF NOT EXISTS message_requests BOOLEAN NOT NULL DEFAULT true;
