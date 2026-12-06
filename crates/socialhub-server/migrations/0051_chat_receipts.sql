-- Delivered and read receipts (docs/specs/chat-receipts.md): one record per chat and device,
-- signed by the device and sealed with the chat's epoch key, overwritten in place. The server
-- sees only when a device updated it, never which message was delivered or read, nor anyone's
-- read-receipt choice. Not part of the chat history: receipts never count as a reply, an unread
-- message or a notification.
CREATE TABLE IF NOT EXISTS chat_receipts (
	conversation_id VARCHAR(36) NOT NULL REFERENCES conversations (id) ON DELETE CASCADE,
	account_id VARCHAR(36) NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
	device_id VARCHAR(36) NOT NULL,
	epoch_id VARCHAR(36) NOT NULL,
	envelope JSONB NOT NULL,
	updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
	PRIMARY KEY (conversation_id, account_id, device_id)
);
