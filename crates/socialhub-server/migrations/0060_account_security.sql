-- Account security (docs/specs/account-security.md): signed-in devices, re-authentication,
-- security alerts and the device gate. No IP addresses, locations or user agent strings.
CREATE TABLE IF NOT EXISTS account_devices (
	id VARCHAR(36) PRIMARY KEY,                 -- random, shown in the device list
	account_id VARCHAR(36) NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
	secret_hash VARCHAR(64) NOT NULL,           -- SHA-256 of the device's random secret
	mls_device_id VARCHAR(36),                  -- the client's MLS device id (push, key packages)
	platform VARCHAR(24) NOT NULL,              -- iphone | ipad | mac | watch | web/<os> | cli | tui | unknown
	created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
	last_seen_at TIMESTAMPTZ NOT NULL DEFAULT now(),
	signed_out_at TIMESTAMPTZ,
	reauth_until TIMESTAMPTZ,
	UNIQUE (account_id, secret_hash)
);
CREATE INDEX IF NOT EXISTS ix_account_devices_account ON account_devices (account_id);

ALTER TABLE login_sessions ADD COLUMN IF NOT EXISTS device_id VARCHAR(36) REFERENCES account_devices (id) ON DELETE CASCADE;
ALTER TABLE login_sessions ADD COLUMN IF NOT EXISTS reauth_until TIMESTAMPTZ;
CREATE INDEX IF NOT EXISTS ix_login_sessions_device ON login_sessions (device_id);

-- Set at the first remote sign-out: from then on only known devices renew with keys alone.
CREATE TABLE IF NOT EXISTS account_device_gate (
	account_id VARCHAR(36) PRIMARY KEY REFERENCES accounts (id) ON DELETE CASCADE,
	gated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Security alerts sent (or held back by the rate limit); kept 90 days.
CREATE TABLE IF NOT EXISTS security_events (
	id BIGSERIAL PRIMARY KEY,
	account_id VARCHAR(36) NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
	kind VARCHAR(32) NOT NULL,
	platform VARCHAR(24),
	method VARCHAR(16),
	notified BOOLEAN NOT NULL DEFAULT false,
	created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ix_security_events_account ON security_events (account_id, created_at DESC);
