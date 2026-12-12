-- Minimal receipts left after the report and its evidence expire. The lookup key is
-- scoped to one reporter and one signed post version; it contains no account identifier.
CREATE TABLE expired_post_report_receipts (
    receipt_key TEXT PRIMARY KEY,
    post_id TEXT NOT NULL REFERENCES posts(id) ON DELETE CASCADE,
    reported_at TIMESTAMPTZ NOT NULL,
    outcome TEXT NOT NULL CHECK (outcome IN ('allowed', 'removed'))
);
CREATE INDEX expired_post_report_receipts_post ON expired_post_report_receipts (post_id);

CREATE FUNCTION clear_expired_post_report_receipts() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    DELETE FROM expired_post_report_receipts WHERE post_id = OLD.id;
    RETURN NEW;
END;
$$;

CREATE TRIGGER expired_post_report_receipts_version_changed
AFTER UPDATE OF header, revision, status ON posts
FOR EACH ROW WHEN (
    OLD.revision IS DISTINCT FROM NEW.revision
    OR (OLD.header->>'payload_digest') IS DISTINCT FROM (NEW.header->>'payload_digest')
    OR (OLD.status IS DISTINCT FROM NEW.status AND NEW.status = 'deleted')
)
EXECUTE FUNCTION clear_expired_post_report_receipts();
