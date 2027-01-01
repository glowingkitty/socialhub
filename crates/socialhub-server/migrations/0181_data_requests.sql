-- Questions and objections about a person's own data (GDPR Art. 15 to 21), sent from
-- Settings, Account (docs/specs/data-requests-in-app.md). A person answers by email. Deleted with
-- the account, or 183 days after the answer (privacy::retention). `email` only for guests: an
-- account is answered at its current address.
CREATE TABLE IF NOT EXISTS data_requests (
    id VARCHAR(36) PRIMARY KEY,
    account_id VARCHAR(36) NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    kind VARCHAR(16) NOT NULL CHECK (kind IN ('object','pause','correct','question')),
    message TEXT NOT NULL,
    email VARCHAR(254),
    language VARCHAR(16) NOT NULL,
    status VARCHAR(16) NOT NULL DEFAULT 'open' CHECK (status IN ('open','answered')),
    answer TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    answered_at TIMESTAMPTZ
);
CREATE INDEX IF NOT EXISTS data_requests_account ON data_requests (account_id);
CREATE INDEX IF NOT EXISTS data_requests_open ON data_requests (created_at) WHERE status = 'open';
