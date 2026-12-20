-- Stable short links for sharing spaces, events, posts and profiles (docs/specs/short-links.md).
-- A code is never reassigned, even if the target's title changes.
CREATE TABLE short_links (
    code TEXT PRIMARY KEY CHECK (code ~ '^[a-z0-9-]{3,15}$'),
    kind TEXT NOT NULL CHECK (kind IN ('space','event','post','profile')),
    target_id TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (kind, target_id)
);
