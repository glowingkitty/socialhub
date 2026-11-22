-- Multi-device sync for owner-encrypted records (contacts first).
-- The server still stores only ciphertext. New metadata: a per-owner change sequence, a
-- tombstone flag, the last client write id (idempotent retries) and the opaque object ids a
-- record references (so unreferenced encrypted photos can be garbage-collected).
-- See docs/specs/contact-sync.md.

ALTER TABLE encrypted_records ADD COLUMN IF NOT EXISTS seq BIGINT NOT NULL DEFAULT 0;
ALTER TABLE encrypted_records ADD COLUMN IF NOT EXISTS deleted BOOLEAN NOT NULL DEFAULT false;
ALTER TABLE encrypted_records ADD COLUMN IF NOT EXISTS write_id VARCHAR(36);
ALTER TABLE encrypted_records ADD COLUMN IF NOT EXISTS object_refs TEXT[] NOT NULL DEFAULT '{}';
-- A tombstone keeps no ciphertext: deleting a contact removes its encrypted payload.
ALTER TABLE encrypted_records ALTER COLUMN envelope DROP NOT NULL;

CREATE TABLE IF NOT EXISTS record_sync (
	owner_id VARCHAR(36) NOT NULL REFERENCES accounts (id),
	seq BIGINT NOT NULL DEFAULT 0,
	-- Tombstones with seq <= pruned_seq were removed; older cursors must resync fully.
	pruned_seq BIGINT NOT NULL DEFAULT 0,
	PRIMARY KEY (owner_id)
);

-- Give existing records a stable order so the first incremental sync returns them.
WITH numbered AS (
	SELECT owner_id, id, row_number() OVER (PARTITION BY owner_id ORDER BY updated_at, id) AS n
	FROM encrypted_records
)
UPDATE encrypted_records r SET seq = numbered.n
FROM numbered WHERE r.owner_id = numbered.owner_id AND r.id = numbered.id AND r.seq = 0;

INSERT INTO record_sync (owner_id, seq)
SELECT owner_id, max(seq) FROM encrypted_records GROUP BY owner_id
ON CONFLICT (owner_id) DO NOTHING;

CREATE INDEX IF NOT EXISTS ix_encrypted_records_changes ON encrypted_records (owner_id, purpose, seq);

-- Existing contact objects predate record references and are never collected automatically;
-- objects created from now on are collected once no live record references them.
ALTER TABLE attachments ADD COLUMN IF NOT EXISTS record_gc BOOLEAN NOT NULL DEFAULT false;
ALTER TABLE attachments ALTER COLUMN record_gc SET DEFAULT true;
