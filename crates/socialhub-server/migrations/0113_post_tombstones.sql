-- Posts shared into a chat (docs/specs/chat-shared-items.md): a recipient whose card asks for a
-- deleted post learns that it was deleted. Only the opaque post id and the time are kept, for
-- 30 days; no author, audience or content.
CREATE TABLE post_tombstones (
    id TEXT PRIMARY KEY,
    deleted_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX post_tombstones_by_age ON post_tombstones (deleted_at);
