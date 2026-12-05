-- Group invite links (docs/specs/group-invite-links.md).
--
-- One link per group. The token in the link's path is random; the server keeps only its
-- SHA-256 hash. The link's secret key lives only in the URL fragment and in the group's sealed
-- name/photo record, so the server can neither read the preview nor forge a join request.
-- A reset stores the next version's hash and drops pending requests of the old link at once.
CREATE TABLE IF NOT EXISTS group_invite_links (
	conversation_id VARCHAR(36) PRIMARY KEY REFERENCES conversations (id) ON DELETE CASCADE,
	version INTEGER NOT NULL,
	token_hash VARCHAR(64) NOT NULL UNIQUE,
	-- The group's name and small photo, sealed with a key from the link's secret (ciphertext).
	preview JSONB NOT NULL,
	expires_at TIMESTAMPTZ NULL,
	max_joins INTEGER NULL,
	joins INTEGER NOT NULL DEFAULT 0,
	created_by VARCHAR(36) NULL REFERENCES accounts (id) ON DELETE SET NULL,
	created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- A device asking to join through a link. `packet` is signed by the joiner and carries a proof
-- that only someone holding the link's secret can make; members' devices check it before one of
-- them adds the joiner in an MLS commit. Deleted when the joiner is added; refused and stale
-- requests are removed by the worker after 7 days.
CREATE TABLE IF NOT EXISTS group_join_requests (
	id VARCHAR(36) PRIMARY KEY,
	conversation_id VARCHAR(36) NOT NULL REFERENCES conversations (id) ON DELETE CASCADE,
	account_id VARCHAR(36) NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
	link_version INTEGER NOT NULL,
	packet JSONB NOT NULL,
	state VARCHAR(8) NOT NULL DEFAULT 'pending',
	-- One member device works on a request at a time (so key packages are not claimed twice).
	lease_device VARCHAR(36) NULL,
	lease_until TIMESTAMPTZ NULL,
	created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
	UNIQUE (conversation_id, account_id)
);
CREATE INDEX IF NOT EXISTS ix_group_join_requests_pending ON group_join_requests (conversation_id) WHERE state = 'pending';

-- A group that has had an invite link allows guests up to the normal group size (100) instead
-- of the 5-member guest rule; guests stay text-only.
ALTER TABLE conversations ADD COLUMN IF NOT EXISTS invite_links BOOLEAN NOT NULL DEFAULT false;
-- Removed by an admin (not left): the link cannot bring them back until an admin adds them.
ALTER TABLE conversation_members ADD COLUMN IF NOT EXISTS removed_by_admin BOOLEAN NOT NULL DEFAULT false;
