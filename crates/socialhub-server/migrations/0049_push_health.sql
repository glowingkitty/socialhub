-- Push delivery health (docs/specs/push-notifications.md): every APNs token and Web Push
-- subscription keeps its failures in a row, the last error and the last delivery, so a token
-- that keeps failing is reported to the admin and shown by "Send test notification".
ALTER TABLE alert_tokens ADD COLUMN IF NOT EXISTS failures integer NOT NULL DEFAULT 0;
ALTER TABLE alert_tokens ADD COLUMN IF NOT EXISTS last_error text;
ALTER TABLE alert_tokens ADD COLUMN IF NOT EXISTS last_failure_at timestamptz;
ALTER TABLE alert_tokens ADD COLUMN IF NOT EXISTS last_success_at timestamptz;
ALTER TABLE voip_tokens ADD COLUMN IF NOT EXISTS failures integer NOT NULL DEFAULT 0;
ALTER TABLE voip_tokens ADD COLUMN IF NOT EXISTS last_error text;
ALTER TABLE voip_tokens ADD COLUMN IF NOT EXISTS last_failure_at timestamptz;
ALTER TABLE voip_tokens ADD COLUMN IF NOT EXISTS last_success_at timestamptz;
ALTER TABLE push_subscriptions ADD COLUMN IF NOT EXISTS failures integer NOT NULL DEFAULT 0;
ALTER TABLE push_subscriptions ADD COLUMN IF NOT EXISTS last_error text;
ALTER TABLE push_subscriptions ADD COLUMN IF NOT EXISTS last_failure_at timestamptz;
ALTER TABLE push_subscriptions ADD COLUMN IF NOT EXISTS last_success_at timestamptz;
