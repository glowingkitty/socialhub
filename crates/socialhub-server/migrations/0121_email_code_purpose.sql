-- Existing unscoped codes must expire at upgrade. A code is only valid for the
-- operation named in the message that delivered it.
ALTER TABLE email_verifications ADD COLUMN purpose text;
ALTER TABLE email_verifications ADD CONSTRAINT email_code_purpose
    CHECK (purpose IN ('signup', 'login', 'legacy_login', 'recovery', 'reauth', 'delete'));
