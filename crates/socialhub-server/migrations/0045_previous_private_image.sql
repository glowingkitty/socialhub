-- Changing a verified private picture (docs/specs/profile-verification.md "Changing the picture").
--
-- When a verified person replaces their private picture and their device can't confirm the new
-- one shows the same person, the badge is removed and the verified picture is kept for 30 days
-- so "Restore previous picture" can bring it back with its badge. Its encrypted media objects
-- stay referenced by a `profile_images` row of kind `private_previous` (so they are not expired
-- and its image check is kept); this table holds when it goes and the verification it had.
-- The maintenance worker deletes both after `expires_at`; the objects then expire like any
-- unreferenced profile media.
CREATE TABLE IF NOT EXISTS previous_private_images (
    account_id VARCHAR(36) PRIMARY KEY REFERENCES accounts(id) ON DELETE CASCADE,
    -- SHA-256 of the kept picture's large variant (as checked).
    image_sha256 VARCHAR(64) NOT NULL,
    -- The verification it had: image_sha256, check_id, method, verified_at, expires_at (ms), packet.
    verification JSONB,
    saved_at TIMESTAMPTZ NOT NULL,
    expires_at TIMESTAMPTZ NOT NULL
);
