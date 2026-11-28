-- Less readable personal data on the server (owner decision 28 Nov 2026, docs/legal/data-inventory.md).
-- Rows that need the server's identifier key (HMAC) are converted by `AppState::migrate` right
-- after this migration, which then drops the old tables.

-- Signup approval by keyed hash of the email, never the address.
CREATE TABLE IF NOT EXISTS signup_allowed (
    email_key VARCHAR(64) PRIMARY KEY,
    added_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Follows: the follower is a keyed hash of their account id; the followed account stays plain
-- (follower counts are public). A database copy shows how many people follow someone, not who.
CREATE TABLE IF NOT EXISTS follow_edges (
    owner_key VARCHAR(64) NOT NULL,
    peer_id VARCHAR(36) NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (owner_key, peer_id)
);
CREATE INDEX IF NOT EXISTS ix_follow_edges_peer ON follow_edges (peer_id);

-- Inactive guest identities are deleted after 90 days without the device connecting.
ALTER TABLE accounts ADD COLUMN IF NOT EXISTS last_seen_at TIMESTAMPTZ NOT NULL DEFAULT now();
CREATE INDEX IF NOT EXISTS ix_accounts_guest_last_seen ON accounts (last_seen_at) WHERE device_origin;

-- Key-release log: a coarse platform label instead of the browser's user agent.
UPDATE key_material_audit SET client = CASE
    WHEN client IS NULL THEN NULL
    WHEN client ILIKE '%iphone%' OR client ILIKE '%ipad%' THEN 'ios'
    WHEN client ILIKE '%macintosh%' OR client ILIKE '%mac os%' THEN 'macos'
    WHEN client ILIKE '%android%' THEN 'android'
    WHEN client ILIKE '%windows%' THEN 'windows'
    WHEN client ILIKE '%linux%' THEN 'linux'
    WHEN client ILIKE 'socialhub%' THEN 'socialhub-app'
    ELSE 'other' END;
