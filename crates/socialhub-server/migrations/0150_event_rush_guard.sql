-- Who can join an event and its rush guard (docs/specs/events-projects.md "Who can join, and the
-- rush guard"). One row per event once someone joins it or the host changes the setting; the row
-- is also the lock that makes parallel joins count one after the other.
CREATE TABLE IF NOT EXISTS event_joining (
    post_id VARCHAR(36) PRIMARY KEY REFERENCES posts(id) ON DELETE CASCADE,
    -- everyone (guests too) | plus (people with Plus, and guests the host has met)
    who VARCHAR(10) NOT NULL DEFAULT 'everyone',
    -- New guests let in per window before the others wait; NULL: the limits settings' value.
    -- "Accept all" doubles it.
    allowance INTEGER,
    -- Joins before this do not count any more (set by "accept all").
    counted_from TIMESTAMPTZ,
    -- New guests wait for the host until then.
    rush_until TIMESTAMPTZ,
    -- People declined all at once may ask again from then on.
    reopened_at TIMESTAMPTZ,
    -- The host's notices about a rush: the last one, and whether someone has asked since.
    notified_at TIMESTAMPTZ,
    notice_due BOOLEAN NOT NULL DEFAULT false
);
CREATE INDEX IF NOT EXISTS ix_event_joining_due ON event_joining (notified_at) WHERE notice_due;

-- Joins by new guests, kept when they leave again (deleted after a day, maintenance).
CREATE TABLE IF NOT EXISTS event_guest_joins (
    post_id VARCHAR(36) NOT NULL REFERENCES posts(id) ON DELETE CASCADE,
    account_id VARCHAR(36) NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    joined_at TIMESTAMPTZ NOT NULL,
    let_in BOOLEAN NOT NULL DEFAULT false,
    PRIMARY KEY (post_id, account_id)
);
CREATE INDEX IF NOT EXISTS ix_event_guest_joins_time ON event_guest_joins (post_id, joined_at);
CREATE INDEX IF NOT EXISTS ix_event_guest_joins_account ON event_guest_joins (account_id);

-- Declined together with others ("decline all"), not as a person.
ALTER TABLE event_rsvps ADD COLUMN IF NOT EXISTS declined_in_bulk BOOLEAN NOT NULL DEFAULT false;
-- How many people wait, for the host's `rush` notice.
ALTER TABLE item_notices ADD COLUMN IF NOT EXISTS count INTEGER;
