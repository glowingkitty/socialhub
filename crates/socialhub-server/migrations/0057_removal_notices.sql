-- Removal requests from anyone, with or without an account (DSA Art. 16 notice and action;
-- docs/specs/removal-requests.md). The contact email is used only to confirm receipt and to
-- answer. Kept like reports: 183 days after the decision (or after it was sent, when it is
-- still open), then deleted (privacy::retention).
CREATE TABLE IF NOT EXISTS removal_notices (
    id VARCHAR(36) PRIMARY KEY,
    about TEXT NOT NULL,
    reason VARCHAR(32) NOT NULL,
    explanation TEXT NOT NULL,
    email VARCHAR(254) NOT NULL,
    status VARCHAR(16) NOT NULL DEFAULT 'open',
    decision JSONB,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    decided_at TIMESTAMPTZ
);
CREATE INDEX IF NOT EXISTS removal_notices_open ON removal_notices (created_at) WHERE status = 'open';
