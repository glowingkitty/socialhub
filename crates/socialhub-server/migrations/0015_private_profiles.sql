-- End-to-end encrypted private profiles (docs/specs/private-profile.md): the details a person
-- shares with people who scan their QR code, sealed with a key the server never sees. One
-- signed packet per owner; the version only grows.
CREATE TABLE private_profiles (
    owner_id VARCHAR(36) PRIMARY KEY REFERENCES accounts(id) ON DELETE CASCADE,
    version BIGINT NOT NULL,
    packet JSONB NOT NULL,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
