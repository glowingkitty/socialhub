-- Cross-posting a public post to the author's other social media through Buffer
-- (docs/specs/crossposting.md). One row per post and Buffer channel: what the author chose and
-- what happened. Never the Buffer API key: the author's device sends it with each request and
-- the server forwards it to Buffer without storing or logging it. Only the author reads rows.
CREATE TABLE crossposts (
    post_id VARCHAR(36) NOT NULL REFERENCES posts(id) ON DELETE CASCADE,
    author_id VARCHAR(36) NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    channel_id VARCHAR(80) NOT NULL,
    organization_id VARCHAR(80) NOT NULL,
    service VARCHAR(32) NOT NULL,
    label VARCHAR(120) NOT NULL,
    notification BOOLEAN NOT NULL DEFAULT false,
    mode VARCHAR(8) NOT NULL CHECK (mode IN ('now', 'queue')),
    status VARCHAR(12) NOT NULL CHECK (status IN ('pending', 'sending', 'sent', 'queued', 'failed')),
    message VARCHAR(500),
    remote_id VARCHAR(80),
    remote_url VARCHAR(500),
    due_at TIMESTAMPTZ,
    attempts INTEGER NOT NULL DEFAULT 0,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (post_id, channel_id)
);
CREATE INDEX crossposts_author_status ON crossposts (author_id, status);
