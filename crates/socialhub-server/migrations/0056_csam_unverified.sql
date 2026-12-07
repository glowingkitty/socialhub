-- A known-CSAM match in pictures a reporter's device supplied (a chat, a profile, a message
-- request) is unverified: nothing proves who sent them. The record names the reporter
-- (account_id, they supplied the material) and the reported account (related_account_id);
-- nobody is suspended automatically and a person reviews it (docs/specs/report-evidence.md).
ALTER TABLE csam_reports ADD COLUMN IF NOT EXISTS verified BOOLEAN NOT NULL DEFAULT true;
ALTER TABLE csam_reports ADD COLUMN IF NOT EXISTS related_account_id VARCHAR(36);
