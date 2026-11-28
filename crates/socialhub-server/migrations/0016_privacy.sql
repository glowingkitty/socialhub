-- GDPR: account deletion, data export and retention (docs/legal/data-inventory.md).

-- Object storage keys still to delete after an account deletion. Holds no personal data, only
-- opaque storage keys; the worker deletes each object and then the row (idempotent).
CREATE TABLE IF NOT EXISTS object_deletions (
    key TEXT PRIMARY KEY,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- One row per completed deletion, without personal data: no account id, email or username,
-- only the kind and how many rows and objects went. Kept 1 year for accountability (Art. 5(2)).
CREATE TABLE IF NOT EXISTS deletion_log (
    id BIGSERIAL PRIMARY KEY,
    kind VARCHAR(8) NOT NULL,           -- guest | account
    deleted_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    counts JSONB NOT NULL
);

-- A deleted identity's random id, so its other devices learn to wipe themselves and connected
-- people see "deleted account". No other data. Kept 90 days.
CREATE TABLE IF NOT EXISTS account_tombstones (
    id VARCHAR(36) PRIMARY KEY,
    deleted_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Sessions of a deleted identity, as token hashes only, until they would have expired (at most
-- one day): a device that still uses one is told `410 account_deleted` and wipes itself.
CREATE TABLE IF NOT EXISTS revoked_sessions (
    token_hash VARCHAR(64) PRIMARY KEY,
    expires_at TIMESTAMPTZ NOT NULL
);

-- For each surviving person: a connection that ended because the peer deleted their account.
-- Read by incremental connection sync (`GET /connections?since=N` returns `removed`). Belongs to
-- the survivor; kept 90 days.
CREATE TABLE IF NOT EXISTS peer_removals (
    owner_id VARCHAR(36) NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
    peer_id VARCHAR(36) NOT NULL,
    removed_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    revision BIGINT NOT NULL DEFAULT nextval('connection_revision'),
    PRIMARY KEY (owner_id, peer_id)
);
CREATE INDEX IF NOT EXISTS ix_peer_removals_revision ON peer_removals (owner_id, revision);

-- Moderation restrictions that must outlive a deleted account so that deleting and signing up
-- again does not lift an active suspension (Art. 17(3)(e), legitimate interest in abuse
-- prevention). Keyed by a hash of the normalised email, never the email itself; kept only until
-- the restriction ends, at most 90 days.
CREATE TABLE IF NOT EXISTS moderation_holds (
    email_hash VARCHAR(64) PRIMARY KEY,
    suspended_until TIMESTAMPTZ,
    public_posts_until TIMESTAMPTZ,
    retain_until TIMESTAMPTZ NOT NULL
);

-- Retention jobs look these up by time.
CREATE INDEX IF NOT EXISTS ix_connection_requests_state ON connection_requests (state);
CREATE INDEX IF NOT EXISTS ix_key_material_audit_created ON key_material_audit (created_at);
CREATE INDEX IF NOT EXISTS ix_outbox_delivered ON outbox (delivered_at) WHERE delivered_at IS NOT NULL;
ALTER TABLE connection_requests ADD COLUMN IF NOT EXISTS created_at TIMESTAMPTZ NOT NULL DEFAULT now();
ALTER TABLE connection_requests ADD COLUMN IF NOT EXISTS decided_at TIMESTAMPTZ;
CREATE OR REPLACE FUNCTION connection_request_decided() RETURNS trigger AS $$
BEGIN
    IF NEW.state IS DISTINCT FROM OLD.state AND NEW.state <> 'pending' THEN
        NEW.decided_at := now();
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;
DROP TRIGGER IF EXISTS connection_request_decided ON connection_requests;
CREATE TRIGGER connection_request_decided BEFORE UPDATE ON connection_requests
    FOR EACH ROW EXECUTE FUNCTION connection_request_decided();
