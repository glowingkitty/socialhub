ALTER TABLE spaces ADD COLUMN hidden_at TIMESTAMPTZ;
ALTER TABLE community_events ADD COLUMN hidden_at TIMESTAMPTZ;
ALTER TABLE removal_notices
    ALTER COLUMN email DROP NOT NULL,
    ADD COLUMN target_kind TEXT,
    ADD COLUMN target_id TEXT,
    ADD COLUMN target_revision INTEGER,
    ADD COLUMN discord_notified_at TIMESTAMPTZ,
    ADD COLUMN discord_notify_after TIMESTAMPTZ NOT NULL DEFAULT now(),
    ADD CONSTRAINT removal_notice_target CHECK (
        (target_kind IS NULL AND target_id IS NULL) OR
        (target_kind IN ('space','event','space_photo') AND target_id IS NOT NULL)
    );

-- Hiding a space also stops serving its photo objects and their credits.
CREATE OR REPLACE FUNCTION space_photo_list(space TEXT, max_count INTEGER DEFAULT 12) RETURNS JSONB LANGUAGE sql STABLE AS $$
    SELECT coalesce(jsonb_agg(jsonb_build_object(
        'id', id, 'space_id', space_id, 'source_url', source_url, 'author', author,
        'licence', licence, 'licence_url', licence_url, 'attribution', attribution
    ) ORDER BY position, id), '[]'::jsonb)
    FROM (SELECT p.* FROM space_photos p JOIN spaces s ON s.id=p.space_id
          WHERE p.space_id=space AND p.hidden_at IS NULL AND s.hidden_at IS NULL
          ORDER BY p.position, p.id LIMIT max_count) photos
$$;
