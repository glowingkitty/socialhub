-- Once a post reaches either engagement threshold, removing engagement cannot reopen it.
ALTER TABLE posts ADD COLUMN engagement_edit_locked BOOLEAN NOT NULL DEFAULT false;

UPDATE posts p SET engagement_edit_locked = true
WHERE p.kind = 'post' AND p.parent_id IS NULL
  AND ((SELECT count(*) FROM post_likes l WHERE l.post_id = p.id) >= 5
    OR (SELECT count(*) FROM posts c WHERE c.root_id = p.id AND c.parent_id IS NOT NULL
      AND c.status IN ('published', 'development_fixture')) >= 3);

CREATE FUNCTION lock_post_edits_on_engagement() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    root_post_id TEXT;
BEGIN
    IF TG_TABLE_NAME = 'post_likes' THEN
        root_post_id := NEW.post_id;
    ELSE
        root_post_id := NEW.root_id;
    END IF;

    -- Serialize threshold checks with other engagement writes and with edits.
    PERFORM 1 FROM posts
    WHERE id = root_post_id AND kind = 'post' AND parent_id IS NULL AND NOT engagement_edit_locked
    FOR NO KEY UPDATE;
    IF NOT FOUND THEN
        RETURN NEW;
    END IF;

    IF TG_TABLE_NAME = 'post_likes' THEN
        IF (SELECT count(*) FROM post_likes WHERE post_id = root_post_id) < 5 THEN
            RETURN NEW;
        END IF;
    ELSE
        IF (SELECT count(*) FROM posts WHERE root_id = root_post_id AND parent_id IS NOT NULL
            AND status IN ('published', 'development_fixture')) < 3 THEN
            RETURN NEW;
        END IF;
    END IF;
    UPDATE posts SET engagement_edit_locked = true WHERE id = root_post_id;
    RETURN NEW;
END;
$$;

CREATE TRIGGER post_like_edit_cutoff AFTER INSERT ON post_likes
FOR EACH ROW EXECUTE FUNCTION lock_post_edits_on_engagement();

CREATE TRIGGER post_comment_edit_cutoff_insert AFTER INSERT ON posts
FOR EACH ROW WHEN (NEW.parent_id IS NOT NULL AND NEW.status IN ('published', 'development_fixture'))
EXECUTE FUNCTION lock_post_edits_on_engagement();

CREATE TRIGGER post_comment_edit_cutoff_publish AFTER UPDATE OF status ON posts
FOR EACH ROW WHEN (NEW.parent_id IS NOT NULL AND OLD.status NOT IN ('published', 'development_fixture')
                   AND NEW.status IN ('published', 'development_fixture'))
EXECUTE FUNCTION lock_post_edits_on_engagement();
