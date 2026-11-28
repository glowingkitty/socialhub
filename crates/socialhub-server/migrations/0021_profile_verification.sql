-- Optional profile verification (docs/specs/profile-verification.md).
--
-- The liveness check and the face match run only on the owner's device. The server keeps only
-- the signed result: that the owner verified, when, and the SHA-256 of the private profile
-- image (large variant) it was verified against. No video, frames, landmarks, embeddings or
-- scores ever reach the server. The row is deleted when the private image changes or is
-- removed, and it is not shown after `expires_at` (12 months).
CREATE TABLE IF NOT EXISTS profile_verifications (
    account_id VARCHAR(36) PRIMARY KEY REFERENCES accounts(id) ON DELETE CASCADE,
    image_sha256 VARCHAR(64) NOT NULL,
    check_id VARCHAR(36) NOT NULL,
    method VARCHAR(64) NOT NULL,
    verified_at TIMESTAMPTZ NOT NULL,
    expires_at TIMESTAMPTZ NOT NULL,
    packet JSONB NOT NULL
);
