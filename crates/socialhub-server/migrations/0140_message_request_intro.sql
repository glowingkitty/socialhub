-- A message request can carry the sender's private name and picture as they are now, sealed on the
-- sender's device to the recipient (docs/specs/message-requests.md "Private name and picture").
-- Ciphertext of one fixed size; only the recipient can fetch and open it.
ALTER TABLE message_requests ADD COLUMN IF NOT EXISTS intro JSON;
