-- Changing the username and the email address (docs/specs/account-changes.md).
ALTER TABLE accounts ADD COLUMN IF NOT EXISTS username_changed_at TIMESTAMPTZ;

-- A username someone gave up: nobody else can take it until held_until. Goes with the account.
CREATE TABLE IF NOT EXISTS username_holds (
    username VARCHAR(40) PRIMARY KEY,
    account_id VARCHAR(36) NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    held_until TIMESTAMPTZ NOT NULL
);
CREATE INDEX IF NOT EXISTS ix_username_holds_account ON username_holds (account_id);

-- A former email address as a keyed hash, so the person's other devices (and a recovery file)
-- that still know the old address keep renewing their sign-in with the account's key.
CREATE TABLE IF NOT EXISTS former_emails (
    account_id VARCHAR(36) NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    email_key VARCHAR(64) NOT NULL,
    last_used_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (account_id, email_key)
);
CREATE INDEX IF NOT EXISTS ix_former_emails_key ON former_emails (email_key);

-- Codes that confirm a new address.
ALTER TABLE email_verifications DROP CONSTRAINT IF EXISTS email_code_purpose;
ALTER TABLE email_verifications ADD CONSTRAINT email_code_purpose
    CHECK (purpose IN ('signup', 'login', 'legacy_login', 'recovery', 'reauth', 'delete', 'email_change'));
