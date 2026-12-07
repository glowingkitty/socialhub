-- Event privacy and sign-ups (docs/specs/events-projects.md "Address and sign-ups").
--
-- Per event, only when something differs from the defaults: whether sign-ups need the host's
-- approval, whether the sign-up form has required questions, and for a PUBLIC event whose
-- address only attendees see, the exact place (the signed payload carries only its digest) and
-- the area circle everyone else sees. The circle's centre is offset at random from the real
-- point once (uniformly within the radius) and kept, so repeated requests cannot average it out.
CREATE TABLE IF NOT EXISTS event_settings (
    post_id VARCHAR(36) PRIMARY KEY REFERENCES posts(id) ON DELETE CASCADE,
    approval BOOLEAN NOT NULL DEFAULT false,
    answers_required BOOLEAN NOT NULL DEFAULT false,
    place JSONB,
    area_lat_e6 INTEGER,
    area_lon_e6 INTEGER,
    area_radius_m INTEGER
);

-- Sign-up approval: none (no approval needed), pending, accepted or declined.
ALTER TABLE event_rsvps ADD COLUMN IF NOT EXISTS approval VARCHAR(10) NOT NULL DEFAULT 'none';
-- The sign-up form's answers, sealed on the attendee's device to the host's receiving key (the
-- server cannot read them). Deleted with the event, when the attendee leaves, or 30 days after
-- the event ends (`answers_expire_at`, maintenance).
ALTER TABLE event_rsvps ADD COLUMN IF NOT EXISTS answers JSONB;
ALTER TABLE event_rsvps ADD COLUMN IF NOT EXISTS answers_expire_at TIMESTAMPTZ;
CREATE INDEX IF NOT EXISTS ix_event_rsvps_answers_expire ON event_rsvps (answers_expire_at)
    WHERE answers_expire_at IS NOT NULL;
