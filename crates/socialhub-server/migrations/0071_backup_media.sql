-- Optional media in the cloud chat backup (docs/specs/chat-history.md "Backups").
-- Each photo or file is its own `chat_blobs` row with purpose 'backup-media', sealed on the
-- device with a key derived from the user's backup key; the current backup lists the ones it
-- uses. The server sees sizes and digests only, never which message a file belongs to.
ALTER TABLE chat_backups ADD COLUMN IF NOT EXISTS media_blob_ids TEXT[] NOT NULL DEFAULT '{}';
