-- Post-quantum identity (docs/reports/post-quantum.md): the account's X-Wing receiving key and
-- ML-DSA-65 signing key with their Ed25519 + ML-DSA-65 binding signatures, as published in the
-- bundle's `pq`. NULL for accounts that have not migrated yet; immutable once set.
ALTER TABLE accounts ADD COLUMN pq_identity JSONB;

-- Pairing keys are X-Wing keys now (1,216 bytes, 1,624 base64 characters); legacy X25519 keys
-- (44 characters) still fit.
ALTER TABLE device_pairs ALTER COLUMN receiving_public_key TYPE VARCHAR(2048);
