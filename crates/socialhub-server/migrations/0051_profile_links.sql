-- Profile links (docs/specs/profile-links.md, owner decision 6 Dec 2026).
--
-- The personal invite link became the profile link: `/u/<account id>#c=<code>&f=<fingerprint>`.
-- `invite_links` keeps each account's code (the SHA-256 hash of a token derived from the master
-- key and the version, as before). Profile links never expire; a reset (the next version)
-- stops the old link at once.
ALTER TABLE invite_links ALTER COLUMN expires_at DROP NOT NULL;
UPDATE invite_links SET expires_at = NULL;

-- Someone who opened a profile link and started a chat with its owner. It allows that pair's
-- 1:1 chat (guests included) and peer cards without an in-person connection; it never makes
-- them connected ("met"). Unique per pair: opening the link again changes nothing.
CREATE TABLE IF NOT EXISTS link_chats (
	sender_id VARCHAR(36) NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
	owner_id VARCHAR(36) NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
	link_version INTEGER NOT NULL,
	created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
	PRIMARY KEY (sender_id, owner_id)
);
CREATE INDEX IF NOT EXISTS ix_link_chats_owner ON link_chats (owner_id, created_at);
