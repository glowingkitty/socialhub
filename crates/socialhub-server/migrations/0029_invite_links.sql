-- Personal invite links and connection requests through them (docs/specs/invite-links.md).
--
-- The link's token is derived on the owner's devices from their master key and the link
-- version; the server keeps only its SHA-256 hash, the version and the expiry. Resetting the
-- link stores the next version's hash, so the old link stops working at once.
CREATE TABLE IF NOT EXISTS invite_links (
	owner_id VARCHAR(36) PRIMARY KEY REFERENCES accounts (id) ON DELETE CASCADE,
	version INTEGER NOT NULL,
	token_hash VARCHAR(64) NOT NULL UNIQUE,
	expires_at TIMESTAMPTZ NOT NULL,
	created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- How a request was made (`qr`, `link`, or NULL: a direct request) and the requester's
-- introduction (private name and photo), sealed to the recipient's receiving key. The server
-- stores only this ciphertext.
ALTER TABLE connection_requests ADD COLUMN IF NOT EXISTS via VARCHAR(8);
ALTER TABLE connection_requests ADD COLUMN IF NOT EXISTS intro JSON;
CREATE INDEX IF NOT EXISTS ix_connection_requests_pair ON connection_requests (sender_id, recipient_id);

-- Email notifications: only sent when the account has no Apple device registered for pushes.
CREATE TABLE IF NOT EXISTS email_settings (
	account_id VARCHAR(36) PRIMARY KEY REFERENCES accounts (id) ON DELETE CASCADE,
	connection_requests BOOLEAN NOT NULL DEFAULT true,
	updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- APNs device tokens for visible notifications (new connection requests). The push names no
-- one: "You have a new connection request".
CREATE TABLE IF NOT EXISTS alert_tokens (
	token VARCHAR(200) PRIMARY KEY,
	account_id VARCHAR(36) NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
	platform VARCHAR(8) NOT NULL,
	environment VARCHAR(12) NOT NULL,
	created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_alert_tokens_account ON alert_tokens (account_id);
