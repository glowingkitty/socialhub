CREATE TABLE post_edit_history (
    post_id VARCHAR(36) NOT NULL REFERENCES posts (id) ON DELETE CASCADE,
    revision INTEGER NOT NULL,
    version_at TIMESTAMPTZ NOT NULL,
    record JSONB NOT NULL,
    PRIMARY KEY (post_id, revision)
);

CREATE FUNCTION archive_published_post_edit() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    snapshot JSONB;
BEGIN
    IF OLD.status IN ('published', 'development_fixture') AND NEW.revision = OLD.revision + 1 THEN
        snapshot := jsonb_build_object(
            'header', OLD.header,
            'payload', OLD.payload,
            'signature', OLD.signature,
            'wrapped_key', OLD.wrapped_key
        );
    ELSIF OLD.status = 'pending_moderation'
          AND OLD.previous IS NOT NULL
          AND NEW.revision = (OLD.previous->>'revision')::INTEGER + 1 THEN
        snapshot := jsonb_build_object(
            'header', OLD.previous->'header',
            'payload', OLD.previous->'payload',
            'signature', OLD.previous->'signature',
            'wrapped_key', OLD.previous->'wrapped_key'
        );
    ELSE
        RETURN NEW;
    END IF;
    INSERT INTO post_edit_history (post_id, revision, version_at, record)
    VALUES (NEW.id, NEW.revision - 1, COALESCE(OLD.edited_at, OLD.created_at), snapshot);
    NEW.edited_at := now();
    RETURN NEW;
END;
$$;

CREATE TRIGGER post_edit_history_publish BEFORE UPDATE OF status, revision ON posts
FOR EACH ROW WHEN (NEW.kind = 'post' AND NEW.parent_id IS NULL
                   AND NEW.status IN ('published', 'development_fixture'))
EXECUTE FUNCTION archive_published_post_edit();
