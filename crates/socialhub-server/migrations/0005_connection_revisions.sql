-- Incremental connection sync: every insert or update of a connection row takes the next value
-- of one sequence, so a client can ask for the rows changed since the revision it last saw
-- (`GET /connections?since=N`) instead of downloading the whole list on every key share.
-- All writers lock the owner's account row first, so per owner the revisions commit in order.
CREATE SEQUENCE IF NOT EXISTS connection_revision;
ALTER TABLE connections ADD COLUMN IF NOT EXISTS revision BIGINT NOT NULL DEFAULT 0;
UPDATE connections SET revision = nextval('connection_revision') WHERE revision = 0;
CREATE OR REPLACE FUNCTION connection_bump_revision() RETURNS trigger AS $$
BEGIN
    NEW.revision := nextval('connection_revision');
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;
DROP TRIGGER IF EXISTS connection_revision_bump ON connections;
CREATE TRIGGER connection_revision_bump BEFORE INSERT OR UPDATE ON connections
    FOR EACH ROW EXECUTE FUNCTION connection_bump_revision();
CREATE INDEX IF NOT EXISTS connections_owner_revision ON connections (owner_id, revision);
