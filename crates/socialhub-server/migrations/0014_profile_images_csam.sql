-- Profile images and CSAM handling (docs/specs/profile-images.md).

-- Results of the stateless image check (no image is stored): who, which kind, the SHA-256 of
-- each checked variant and the outcome. Recipients of a private image verify its hash here.
CREATE TABLE IF NOT EXISTS image_checks (
    id VARCHAR(36) PRIMARY KEY,
    account_id VARCHAR(36) NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    kind VARCHAR(8) NOT NULL,
    sha256s TEXT[] NOT NULL,
    ok BOOLEAN NOT NULL,
    result JSONB NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_image_checks_account ON image_checks (account_id, created_at);

-- The current profile images. Public: plaintext objects (thumb, large). Private: the ids of the
-- end-to-end encrypted media objects; their keys travel only in peer cards and owner records.
CREATE TABLE IF NOT EXISTS profile_images (
    account_id VARCHAR(36) NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    kind VARCHAR(8) NOT NULL,
    check_id VARCHAR(36) NOT NULL,
    objects TEXT[] NOT NULL,
    ai_generated DOUBLE PRECISION,
    ai BOOLEAN NOT NULL DEFAULT false,
    version BIGINT NOT NULL DEFAULT 1,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (account_id, kind)
);

-- Known CSAM matches: what is needed for the legally required report. The images themselves
-- are kept only as objects encrypted with the evidence key; no reviewer tool decrypts them.
CREATE TABLE IF NOT EXISTS csam_reports (
    id VARCHAR(36) PRIMARY KEY,
    account_id VARCHAR(36) NOT NULL,
    context VARCHAR(32) NOT NULL,
    reference VARCHAR(36) NOT NULL,
    provider VARCHAR(16),
    detail JSONB,
    image_hashes TEXT[] NOT NULL,
    objects INTEGER NOT NULL,
    status VARCHAR(16) NOT NULL,
    created_at TIMESTAMPTZ NOT NULL,
    retain_until TIMESTAMPTZ NOT NULL,
    reported_at TIMESTAMPTZ,
    authority_reference TEXT
);
