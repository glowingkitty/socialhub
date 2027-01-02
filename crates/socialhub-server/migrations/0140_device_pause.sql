-- Guest and Plus: without Plus an account is used on one device. The others are paused, never signed
-- out: they keep everything they hold and go on when Plus is back or the person chooses them
-- (docs/specs/account-security.md "One device").
ALTER TABLE account_devices ADD COLUMN IF NOT EXISTS paused_at TIMESTAMPTZ;
