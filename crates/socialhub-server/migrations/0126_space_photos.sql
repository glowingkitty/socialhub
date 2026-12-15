CREATE TABLE space_photos (
    id TEXT PRIMARY KEY,
    space_id TEXT NOT NULL REFERENCES spaces(id) ON DELETE CASCADE,
    object_key TEXT NOT NULL,
    mime TEXT NOT NULL CHECK (mime IN ('image/jpeg','image/png','image/webp')),
    source_url TEXT NOT NULL,
    author TEXT NOT NULL,
    licence TEXT NOT NULL,
    licence_url TEXT,
    attribution TEXT NOT NULL,
    position INTEGER NOT NULL DEFAULT 0,
    hidden_at TIMESTAMPTZ,
    UNIQUE (space_id, source_url)
);

CREATE INDEX space_photos_visible ON space_photos (space_id, position, id) WHERE hidden_at IS NULL;

CREATE FUNCTION space_photo_list(space TEXT, max_count INTEGER DEFAULT 12) RETURNS JSONB LANGUAGE sql STABLE AS $$
    SELECT coalesce(jsonb_agg(jsonb_build_object(
        'id', id, 'space_id', space_id, 'source_url', source_url, 'author', author,
        'licence', licence, 'licence_url', licence_url, 'attribution', attribution
    ) ORDER BY position, id), '[]'::jsonb)
    FROM (SELECT * FROM space_photos WHERE space_id = space AND hidden_at IS NULL
          ORDER BY position, id LIMIT max_count) photos
$$;
