-- Paid plans, live mode (docs/specs/subscriptions.md section 7). Stripe never learns the account
-- id: Checkout gets a random per-account reference (16 random bytes, base64url) instead, so
-- nothing Stripe holds can be joined with our account ids. The same for Apple: the apps pass a
-- random per-account UUID (`apple_token`) as StoreKit's `appAccountToken`. Goes with the account.
CREATE TABLE IF NOT EXISTS billing_refs (
    account_id VARCHAR(36) PRIMARY KEY REFERENCES accounts (id) ON DELETE CASCADE,
    billing_ref VARCHAR(32) NOT NULL UNIQUE,
    apple_token UUID NOT NULL UNIQUE DEFAULT gen_random_uuid(),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- When the worker last reconciled with Stripe (its event list and overdue subscriptions), so a
-- missed webhook is applied within minutes. No personal data.
CREATE TABLE IF NOT EXISTS billing_sync (
    name VARCHAR(32) PRIMARY KEY,
    ran_at TIMESTAMPTZ NOT NULL
);
