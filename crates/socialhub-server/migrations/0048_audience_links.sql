-- Audience link keys (docs/reports/post-quantum.md §7): one key per (author, connection), sent
-- once as a hybrid X-Wing grant (`packet`, signed by the author) and kept by the author sealed
-- with their own master key (`owner_envelope`). New audience versions then seal their key to
-- each reader under that reader's link key (grant v3, about 400 bytes instead of 2 KB).
CREATE TABLE audience_links (
    id TEXT PRIMARY KEY,
    owner_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    peer_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    packet JSONB NOT NULL,
    owner_envelope JSONB NOT NULL,
    -- The link grant is hybrid (v2): only such links may carry keys of a version flagged `pq`.
    pq BOOLEAN NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX audience_links_owner ON audience_links(owner_id, peer_id);
CREATE INDEX audience_links_peer ON audience_links(peer_id, owner_id);
