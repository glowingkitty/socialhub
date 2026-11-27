-- Real posting: private close-friend status, deletion, public-post moderation and reports.
--
-- Close friends are private to the author (docs/specs/posting.md "What the server can infer").
-- The author keeps the list in an end-to-end encrypted owner record; every met connection gets
-- an equally sized packet for each close-friends audience version (the real key or a decoy).
-- The server-side `close` flag is retired: existing values are erased.
UPDATE connections SET close = false WHERE close;
-- `min_close_version` keeps one non-secret meaning: the first close-friends version a
-- connection must hold a packet for (the version current when they connected).

-- Signed key check and optional history chain of an audience version (inside the manifest).
-- No column is needed: both are part of `signed_manifest`.

-- Posts: moderation outcome for public posts and author deletion.
ALTER TABLE posts ADD COLUMN IF NOT EXISTS moderation JSONB;
ALTER TABLE posts ADD COLUMN IF NOT EXISTS deleted_at TIMESTAMPTZ;
CREATE INDEX IF NOT EXISTS ix_posts_author_sequence ON posts (author_id, sequence DESC);
CREATE INDEX IF NOT EXISTS ix_posts_status ON posts (status) WHERE status IN ('pending_moderation','held','restricted');

-- Reports on posts, profiles and chat messages. Evidence for an end-to-end encrypted post is
-- the reporter's disclosure of that one post's content key (verified against the author's
-- signature); chat messages and profiles carry the reporter's plaintext (unverified).
CREATE TABLE IF NOT EXISTS reports (
    id VARCHAR(36) PRIMARY KEY,
    reporter_id VARCHAR(36) NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    target_kind VARCHAR(16) NOT NULL,
    target_id VARCHAR(36) NOT NULL,
    subject_id VARCHAR(36),
    reason VARCHAR(32) NOT NULL,
    note TEXT NOT NULL DEFAULT '',
    evidence JSONB NOT NULL,
    verified BOOLEAN NOT NULL DEFAULT false,
    verdict JSONB,
    status VARCHAR(16) NOT NULL DEFAULT 'open',
    decision JSONB,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    decided_at TIMESTAMPTZ,
    UNIQUE (reporter_id, target_kind, target_id)
);
CREATE INDEX IF NOT EXISTS ix_reports_status ON reports (status, created_at);
CREATE INDEX IF NOT EXISTS ix_reports_target ON reports (target_kind, target_id);

-- What a reader hid (every report hides its post for the reporter at once).
CREATE TABLE IF NOT EXISTS post_hides (
    account_id VARCHAR(36) NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    post_id VARCHAR(36) NOT NULL REFERENCES posts(id) ON DELETE CASCADE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (account_id, post_id)
);
