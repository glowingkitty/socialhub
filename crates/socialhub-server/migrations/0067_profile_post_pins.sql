ALTER TABLE posts ADD COLUMN profile_pinned_at TIMESTAMPTZ;

CREATE INDEX ix_profile_post_pins ON posts (author_id, profile_pinned_at DESC, sequence DESC)
WHERE profile_pinned_at IS NOT NULL AND kind = 'post' AND parent_id IS NULL;
