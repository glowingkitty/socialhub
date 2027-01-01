-- The guest limit and the operator's daily numbers (docs/specs/guest-limit-and-numbers.md).
-- Nothing here names or points at a person: one setting, and totals per day.

-- Settings the operator changes on the running server (`socialhub-server guest-limit set`); each
-- change is a row in moderator_audit. Registering a guest locks the row, so the places are
-- counted one registration after the other.
CREATE TABLE IF NOT EXISTS server_limits (
    name VARCHAR(32) PRIMARY KEY,
    value BIGINT NOT NULL CHECK (value >= 0),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
INSERT INTO server_limits (name, value) VALUES ('guests', 500) ON CONFLICT DO NOTHING;
-- The guests that count: no email, not one of our own test runs.
CREATE INDEX IF NOT EXISTS ix_accounts_guests ON accounts (created_at) WHERE email IS NULL AND NOT synthetic;

-- One row per day (Europe/Berlin). `missed`: nothing was collected that day, so the totals hold
-- only what can still be counted afterwards. `late`: collected more than 3 hours after midnight.
CREATE TABLE IF NOT EXISTS daily_totals (
    day DATE PRIMARY KEY,
    collected_at TIMESTAMPTZ NOT NULL,
    missed BOOLEAN NOT NULL DEFAULT false,
    late BOOLEAN NOT NULL DEFAULT false,
    totals JSONB NOT NULL
);

-- Sums of things the server does not keep otherwise (emails sent, photos and videos checked).
CREATE TABLE IF NOT EXISTS daily_counters (
    day DATE NOT NULL,
    name VARCHAR(32) NOT NULL,
    count BIGINT NOT NULL,
    PRIMARY KEY (day, name)
);

-- Messages to the operator: one per cause, day and channel. The text holds totals only.
CREATE TABLE IF NOT EXISTS operator_messages (
    cause VARCHAR(32) NOT NULL,
    day DATE NOT NULL,
    channel VARCHAR(8) NOT NULL,          -- email | discord
    -- What it was about when the same cause can come back (the limit that was nearly reached).
    about VARCHAR(32) NOT NULL DEFAULT '',
    subject TEXT NOT NULL,
    body TEXT NOT NULL,
    -- waiting | sending | sent | failed. `sending` is set before the message goes out and never
    -- retried, so a crash in between cannot send it twice.
    state VARCHAR(8) NOT NULL DEFAULT 'waiting',
    attempts INTEGER NOT NULL DEFAULT 0,
    next_attempt_at TIMESTAMPTZ NOT NULL DEFAULT to_timestamp(0),
    PRIMARY KEY (cause, day, channel)
);
