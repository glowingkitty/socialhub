-- Chunked, end-to-end encrypted media for chats and private posts.
-- The server stores ciphertext chunks (one S3 object per chunk), their sizes and SHA-256
-- digests, and the routing metadata needed for authorization and retention. Keys, nonces,
-- MIME types, file names and plaintext digests live only in encrypted message/post bodies.
-- See docs/specs/media.md.

CREATE TABLE IF NOT EXISTS media_objects (
	id VARCHAR(36) NOT NULL PRIMARY KEY,
	owner_id VARCHAR(36) NOT NULL REFERENCES accounts (id),
	purpose VARCHAR(16) NOT NULL,            -- chat | post
	conversation_id VARCHAR(36),             -- chat media only
	size BIGINT NOT NULL,                    -- total ciphertext bytes
	chunk_count INTEGER NOT NULL,
	status VARCHAR(16) NOT NULL DEFAULT 'uploading', -- uploading | ready | expired
	created_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT now(),
	completed_at TIMESTAMP WITH TIME ZONE,
	expires_at TIMESTAMP WITH TIME ZONE
);
CREATE INDEX IF NOT EXISTS ix_media_objects_owner ON media_objects (owner_id, created_at);
CREATE INDEX IF NOT EXISTS ix_media_objects_expiry ON media_objects (status, expires_at);

CREATE TABLE IF NOT EXISTS media_chunks (
	object_id VARCHAR(36) NOT NULL REFERENCES media_objects (id) ON DELETE CASCADE,
	chunk_index INTEGER NOT NULL,
	size INTEGER NOT NULL,
	digest VARCHAR(64) NOT NULL,
	PRIMARY KEY (object_id, chunk_index)
);

CREATE TABLE IF NOT EXISTS post_media (
	post_id VARCHAR(36) NOT NULL,
	object_id VARCHAR(36) NOT NULL REFERENCES media_objects (id),
	PRIMARY KEY (post_id, object_id)
);
CREATE INDEX IF NOT EXISTS ix_post_media_object ON post_media (object_id);
