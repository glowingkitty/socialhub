-- Synthetic test and check accounts (owner, 4 Dec 2026): accounts made by this project's own
-- automation never appear for real people in public discovery (the People directory, user
-- search, guest previews and public posts). Flagged at signup outside development; existing ones
-- are backfilled here. The rule matches `directory::synthetic_test_address`.
ALTER TABLE accounts ADD COLUMN IF NOT EXISTS synthetic BOOLEAN NOT NULL DEFAULT false;
UPDATE accounts SET synthetic = true
 WHERE NOT synthetic AND email IS NOT NULL AND (
       lower(split_part(email, '@', 1)) LIKE 'socialhub-check-%'
    OR lower(split_part(email, '@', 1)) LIKE '%socialhub-smoke-%'
    OR lower(split_part(email, '@', 2)) IN ('example.test', 'example.org', 'example.com'));
