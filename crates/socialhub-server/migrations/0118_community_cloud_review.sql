ALTER TABLE community_moderation_policies
    ADD COLUMN cloud_scope TEXT CHECK (cloud_scope IN ('images', 'images_and_text')),
    ADD COLUMN cloud_rules TEXT NOT NULL DEFAULT '' CHECK (length(cloud_rules) <= 2000),
    ADD COLUMN review_version BIGINT NOT NULL DEFAULT 0;

-- Give every community a lockable default row before an admin can turn on cloud review.
INSERT INTO community_moderation_policies(community_id) SELECT id FROM communities
ON CONFLICT(community_id) DO NOTHING;

ALTER TABLE community_members ADD COLUMN cloud_review_version BIGINT;

-- Minute counts are rate-limit state only. The day and month ceilings are checked under
-- the community policy lock, including outstanding reservations.
CREATE TABLE community_cloud_quota (
    community_id TEXT NOT NULL REFERENCES communities(id) ON DELETE CASCADE,
    minute TIMESTAMPTZ NOT NULL,
    checks INTEGER NOT NULL CHECK (checks > 0),
    PRIMARY KEY (community_id, minute)
);

-- No per-message rows, content, identifiers, hashes or provider response JSON.
CREATE TABLE community_cloud_cost (
    community_id TEXT NOT NULL REFERENCES communities(id) ON DELETE CASCADE,
    day DATE NOT NULL,
    kind TEXT NOT NULL CHECK (kind IN ('image', 'text')),
    model TEXT NOT NULL,
    category TEXT NOT NULL,
    checks BIGINT NOT NULL,
    images BIGINT NOT NULL,
    input_tokens BIGINT NOT NULL,
    unpriced_checks BIGINT NOT NULL,
    cost_picodollars BIGINT NOT NULL,
    PRIMARY KEY (community_id, day, kind, model, category)
);

CREATE TABLE community_media_sends (
    community_id TEXT NOT NULL REFERENCES communities(id) ON DELETE CASCADE,
    account_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    sent_at TIMESTAMPTZ NOT NULL,
    items INTEGER NOT NULL CHECK (items BETWEEN 1 AND 10)
);
CREATE INDEX community_media_sends_by_sender ON community_media_sends(community_id,account_id,sent_at);
