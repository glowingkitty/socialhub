-- Deleted chats (docs/specs/chat-reminders.md "Deleting a chat"). Deleting a chat removes it from
-- every device of the account until someone else writes again. The server keeps only which
-- conversation the account deleted and up to which message sequence: no content, no names.
-- `/chats` leaves the chat out until another member's message comes after it, reply reminders
-- ignore everything up to it, and devices drop their copies of those messages.

CREATE TABLE IF NOT EXISTS chat_deletions (
	account_id VARCHAR(36) NOT NULL REFERENCES accounts (id),
	conversation_id VARCHAR(36) NOT NULL REFERENCES conversations (id),
	through_sequence INTEGER NOT NULL,
	deleted_at TIMESTAMPTZ NOT NULL DEFAULT now(),
	PRIMARY KEY (account_id, conversation_id)
);
