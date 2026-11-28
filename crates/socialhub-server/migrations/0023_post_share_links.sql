-- Share links for single posts (docs/specs/posting.md "Share links"). A link is
-- `/s/<token>#k=<content key>`: the server stores only a hash of the token and never sees the
-- key (the URL fragment is not sent to servers). Stopping sharing deletes the rows, and the
-- author's app re-encrypts the post with a new content key, so an old key opens nothing.
CREATE TABLE IF NOT EXISTS post_share_links (
    token_hash VARCHAR(64) PRIMARY KEY,
    post_id VARCHAR(36) NOT NULL REFERENCES posts(id) ON DELETE CASCADE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_post_share_links_post ON post_share_links (post_id);
