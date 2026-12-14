-- Paid plans through Stripe (docs/specs/subscriptions.md "Payments"). Stripe is the merchant of
-- record; this server keeps only the Stripe customer and subscription ids, the plan they pay for
-- and the billing period. No card, address, name or email.

-- One Stripe customer per account, made by the first Checkout.
CREATE TABLE IF NOT EXISTS billing_customers (
    account_id VARCHAR(36) PRIMARY KEY REFERENCES accounts (id) ON DELETE CASCADE,
    customer_id VARCHAR(64) NOT NULL UNIQUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- The subscriptions Stripe reported. `accounts.plan` is the highest plan of an entitled one
-- (active, trialing, or past_due while Stripe retries the payment).
CREATE TABLE IF NOT EXISTS billing_subscriptions (
    subscription_id VARCHAR(64) PRIMARY KEY,
    account_id VARCHAR(36) NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
    customer_id VARCHAR(64) NOT NULL,
    -- plus | pro | max
    plan VARCHAR(16) NOT NULL,
    -- month | year
    billing_interval VARCHAR(8) NOT NULL,
    -- Stripe's status: incomplete, incomplete_expired, trialing, active, past_due, canceled,
    -- unpaid, paused.
    status VARCHAR(24) NOT NULL,
    -- Quota months start on this anchor's day (docs/specs/subscriptions.md "Billing months").
    anchor TIMESTAMPTZ NOT NULL,
    current_period_start TIMESTAMPTZ NOT NULL,
    current_period_end TIMESTAMPTZ NOT NULL,
    cancel_at_period_end BOOLEAN NOT NULL DEFAULT false,
    -- paid | failed, from the last invoice event.
    last_payment VARCHAR(8),
    -- Stripe's `created` (seconds) of the newest event applied: older events are ignored, so
    -- out-of-order delivery cannot roll the state back.
    event_created BIGINT NOT NULL DEFAULT 0,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_billing_subscriptions_account ON billing_subscriptions (account_id);

-- Webhook events already handled (Stripe delivers at least once). Pruned after 60 days.
CREATE TABLE IF NOT EXISTS billing_events (
    event_id VARCHAR(64) PRIMARY KEY,
    event_type VARCHAR(64) NOT NULL,
    received_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_billing_events_received ON billing_events (received_at);

-- Subscriptions of erased accounts, cancelled at Stripe by the worker (no account id kept).
CREATE TABLE IF NOT EXISTS billing_cancellations (
    subscription_id VARCHAR(64) PRIMARY KEY,
    attempts INT NOT NULL DEFAULT 0,
    next_attempt_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

