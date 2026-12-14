-- Paid plans (docs/specs/subscriptions.md section 7): Stripe on the web (merchant of record) and
-- Apple In-App Purchase in the apps. This server keeps only the Stripe customer id, the
-- subscription ids (Apple: the original transaction id), the plan they pay for and the billing
-- period. No card, address, name or email.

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
    -- Stripe's customer id; 'apple' for App Store subscriptions.
    customer_id VARCHAR(64) NOT NULL,
    -- stripe | apple: where it was bought, and where it is changed or cancelled.
    source VARCHAR(8) NOT NULL DEFAULT 'stripe',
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
    -- The newest applied event's time (Stripe: `created` in seconds; Apple: `signedDate` in
    -- ms): older events are ignored, so out-of-order delivery cannot roll the state back.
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


-- The upload-time AI check of a public draft's item takes it from the plan's quota at once;
-- posting the item later does not count it again (quota.rs `prepay_check`). Rows of items never
-- posted go with the media object.
CREATE TABLE IF NOT EXISTS quota_prepaid (
    object_id VARCHAR(36) PRIMARY KEY REFERENCES media_objects (id) ON DELETE CASCADE,
    account_id VARCHAR(36) NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
    metric VARCHAR(24) NOT NULL,
    amount BIGINT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Launch promo (owner decision, 14 Dec 2026): a one-time welcome note and one reminder about
-- 7 days before the end.
ALTER TABLE promo_grants ADD COLUMN IF NOT EXISTS welcomed_at TIMESTAMPTZ;
ALTER TABLE promo_grants ADD COLUMN IF NOT EXISTS reminded_at TIMESTAMPTZ;

-- Publishing becomes paid with this release, so the first 100 email-verified accounts get
-- their free month of Plus from now on: earlier grants (from when posting was free) restart,
-- and accounts that signed up before the promo existed fill the remaining slots in signup
-- order. The counter only grows, so deleted accounts still count against the 100.
UPDATE promo_grants SET granted_at = now(), expires_at = now() + interval '30 days',
    welcomed_at = NULL, reminded_at = NULL;
INSERT INTO promo_grants (account_id, granted_at, expires_at)
SELECT a.id, now(), now() + interval '30 days'
  FROM accounts a
 WHERE a.email IS NOT NULL
   AND NOT EXISTS (SELECT 1 FROM promo_grants g WHERE g.account_id = a.id)
 ORDER BY a.created_at
 LIMIT GREATEST(0, 100 - (SELECT granted FROM promo_counters WHERE name = 'launch'));
UPDATE promo_counters
   SET granted = GREATEST(granted, (SELECT count(*) FROM promo_grants))
 WHERE name = 'launch';
