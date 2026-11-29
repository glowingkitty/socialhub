-- AI-generated checks at upload (owner decision, 29 Nov 2026; docs/specs/posting.md "AI labels"):
-- the composer asks for a public draft's media to be checked as soon as they are uploaded, so
-- the author sees the label before posting. Only the verdict is kept, per media object, never
-- the media or its key; posting reuses it instead of checking again. The row goes with the object.
CREATE TABLE IF NOT EXISTS media_ai_checks (
    object_id VARCHAR(36) PRIMARY KEY REFERENCES media_objects(id) ON DELETE CASCADE,
    owner_id VARCHAR(36) NOT NULL,
    -- Every object the check looked at (the file and its variants), so a post with other
    -- variants is checked again.
    fingerprint TEXT NOT NULL,
    score DOUBLE PRECISION NOT NULL,
    ai BOOLEAN NOT NULL,
    calls INTEGER NOT NULL,
    checked_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
