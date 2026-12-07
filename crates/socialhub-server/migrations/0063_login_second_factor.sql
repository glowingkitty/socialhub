-- Login with a password proof and a per-account second step on new devices
-- (docs/specs/login.md), and an expiry for review demo accounts (docs/specs/test-accounts.md).
ALTER TABLE accounts ADD COLUMN password_verifier bytea;
ALTER TABLE accounts ADD COLUMN second_factor varchar(16) NOT NULL DEFAULT 'email'
    CHECK (second_factor IN ('email', 'authenticator', 'off'));
ALTER TABLE accounts ADD COLUMN expires_at timestamptz;
-- Accounts that already log in with an authenticator app keep it.
UPDATE accounts SET second_factor = 'authenticator'
    WHERE id IN (SELECT account_id FROM account_authenticators WHERE secret IS NOT NULL);
CREATE INDEX accounts_expires_at ON accounts (expires_at) WHERE expires_at IS NOT NULL;

CREATE TABLE login_tickets (
    id_hash varchar(64) PRIMARY KEY,
    account_id varchar(36) NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    method varchar(16) NOT NULL,
    verification_id varchar(36),
    migration boolean NOT NULL DEFAULT false,
    attempts int NOT NULL DEFAULT 0,
    expires_at timestamptz NOT NULL
);
CREATE INDEX login_tickets_account ON login_tickets (account_id);
