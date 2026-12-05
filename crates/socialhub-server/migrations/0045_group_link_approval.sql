-- Group invite links (docs/specs/group-invite-links.md, owner correction 5 Dec 2026): by default an
-- admin approves each person who joins by link ("Approve each person who joins"); "Anyone with the
-- link can join" lets any member's device add them. A request is only added once approved (or when
-- approval is off).
ALTER TABLE group_invite_links ADD COLUMN approval boolean NOT NULL DEFAULT true;
ALTER TABLE group_join_requests ADD COLUMN approved boolean NOT NULL DEFAULT false;
