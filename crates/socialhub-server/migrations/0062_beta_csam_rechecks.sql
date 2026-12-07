-- Record a release atomically, including when a paid-partnership answer publishes the post.
-- No foreign key: deletion of a post must not discard a release before the admin is notified.
CREATE TABLE beta_csam_rechecks (
    post_id VARCHAR(36) NOT NULL,
    media_hash TEXT NOT NULL,
    published_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    notified_at TIMESTAMPTZ,
    due_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    rechecked_at TIMESTAMPTZ,
    result TEXT,
    PRIMARY KEY (post_id, media_hash)
);
CREATE INDEX beta_csam_due ON beta_csam_rechecks(due_at) WHERE rechecked_at IS NULL;
CREATE INDEX beta_csam_unnotified ON beta_csam_rechecks(published_at) WHERE notified_at IS NULL;

CREATE FUNCTION log_beta_csam_release() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF NEW.status = 'published' AND NEW.visibility = 'public'
       AND NEW.kind = 'post' AND NEW.parent_id IS NULL
       AND NEW.moderation->>'beta_csam_deferred' = 'true'
       AND NEW.payload->'media' IS NOT NULL THEN
        INSERT INTO beta_csam_rechecks(post_id, media_hash)
        VALUES (NEW.id, encode(sha256(convert_to((NEW.payload->'media')::jsonb::text, 'UTF8')), 'hex'))
        ON CONFLICT (post_id, media_hash) DO UPDATE SET rechecked_at=NULL, result=NULL, due_at=now()
        WHERE beta_csam_rechecks.result='superseded';
    END IF;
    RETURN NEW;
END $$;

CREATE TRIGGER log_beta_csam_release AFTER UPDATE OF status, moderation, payload ON posts
FOR EACH ROW EXECUTE FUNCTION log_beta_csam_release();
