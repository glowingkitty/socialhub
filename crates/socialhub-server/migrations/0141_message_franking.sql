-- Provable reports of chat messages and message requests (docs/specs/report-evidence.md "Chats").
-- The sender's commitment to the encrypted message: an HMAC under a random key that only the
-- people in the chat have. It says nothing about the content.
ALTER TABLE chat_messages ADD COLUMN IF NOT EXISTS commitment VARCHAR(44);
ALTER TABLE message_requests ADD COLUMN IF NOT EXISTS commitment VARCHAR(44);
