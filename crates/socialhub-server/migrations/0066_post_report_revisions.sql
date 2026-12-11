ALTER TABLE reports ADD COLUMN post_revision INTEGER;

-- Verified post evidence already records the revision. Older reports predate post editing.
UPDATE reports
SET post_revision = COALESCE((evidence->>'revision')::INTEGER, 0)
WHERE target_kind = 'post';

ALTER TABLE reports DROP CONSTRAINT reports_reporter_id_target_kind_target_id_key;
CREATE UNIQUE INDEX ux_reports_reporter_target_revision
    ON reports (reporter_id, target_kind, target_id, COALESCE(post_revision, -1));
