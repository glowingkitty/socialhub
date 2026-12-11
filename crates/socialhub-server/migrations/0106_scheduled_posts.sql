ALTER TABLE audience_epochs ADD COLUMN frozen_for VARCHAR(36);
ALTER TABLE audience_epochs DROP CONSTRAINT audience_epochs_owner_id_kind_version_key;
CREATE UNIQUE INDEX audience_epochs_shared_version ON audience_epochs (owner_id, kind, version)
    WHERE frozen_for IS NULL;
CREATE UNIQUE INDEX audience_epochs_frozen_post ON audience_epochs (frozen_for)
    WHERE frozen_for IS NOT NULL;

CREATE TABLE scheduled_post_creations (
    id VARCHAR(36) PRIMARY KEY,
    author_id VARCHAR(36) NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    created_at TIMESTAMPTZ NOT NULL
);
CREATE INDEX scheduled_post_creations_by_author ON scheduled_post_creations(author_id, created_at);
CREATE INDEX scheduled_post_creations_expiry ON scheduled_post_creations(created_at);

ALTER TABLE posts ADD COLUMN scheduled_at TIMESTAMPTZ;
CREATE INDEX scheduled_posts_due ON posts (scheduled_at) WHERE status = 'scheduled';
CREATE INDEX scheduled_posts_author ON posts (author_id, scheduled_at) WHERE scheduled_at IS NOT NULL;
ALTER TABLE posts ADD CONSTRAINT unpublished_schedule
    CHECK (scheduled_at IS NULL OR status NOT IN ('published', 'development_fixture'));

ALTER TABLE crossposts DROP CONSTRAINT crossposts_mode_check;
ALTER TABLE crossposts ADD CONSTRAINT crossposts_mode_check CHECK (mode IN ('now', 'queue', 'schedule'));
