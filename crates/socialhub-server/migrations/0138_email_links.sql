-- One-tap unsubscribe (docs/specs/emails.md). `plan_reminders`: the reminder before a free month
-- ends. `link_hash`: SHA-256 of the account's signed email-settings link, so the link in an email
-- names no account and a database copy cannot open it.
ALTER TABLE email_settings ADD COLUMN IF NOT EXISTS plan_reminders BOOLEAN NOT NULL DEFAULT true;
ALTER TABLE email_settings ADD COLUMN IF NOT EXISTS link_hash VARCHAR(64);
CREATE UNIQUE INDEX IF NOT EXISTS ux_email_settings_link_hash ON email_settings (link_hash);
