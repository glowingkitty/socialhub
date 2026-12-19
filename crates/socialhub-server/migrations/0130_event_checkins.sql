-- Event check-ins ("I'm here", docs/specs/check-ins.md): one per account at a time, written only
-- after the tap, dropped when the event ends. The event id is plain text: an account event, a
-- community listing or an event bundled in the apps. Space check-ins are never stored here.
CREATE TABLE event_checkins (
    account_id VARCHAR(36) PRIMARY KEY REFERENCES accounts(id) ON DELETE CASCADE,
    event_id TEXT NOT NULL,
    checked_in_at TIMESTAMPTZ NOT NULL,
    ends_at TIMESTAMPTZ NOT NULL
);
CREATE INDEX event_checkins_event ON event_checkins (event_id, ends_at);
CREATE INDEX event_checkins_ends ON event_checkins (ends_at);
