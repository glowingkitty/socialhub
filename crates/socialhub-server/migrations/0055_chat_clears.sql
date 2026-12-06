-- "Clear chat" for everyone (docs/specs/chat-clear.md). The clear itself is an end-to-end
-- encrypted message; this row only lets the server keep the clear line out of reply reminders
-- and out of the "someone wrote again" check for deleted chats. One row per chat: the newest.
CREATE TABLE IF NOT EXISTS chat_clears (
	conversation_id VARCHAR(36) NOT NULL PRIMARY KEY REFERENCES conversations (id) ON DELETE CASCADE,
	through_sequence INTEGER NOT NULL,
	clear_sequence INTEGER NOT NULL,
	cleared_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT now()
);
