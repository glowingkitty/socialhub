CREATE TABLE contact_invites (
    token_hash TEXT PRIMARY KEY,
    owner_id VARCHAR(36) NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    expires_at TIMESTAMPTZ NOT NULL,
    request_id VARCHAR(36) REFERENCES connection_requests(id) ON DELETE CASCADE
);
CREATE INDEX contact_invites_owner ON contact_invites(owner_id);
