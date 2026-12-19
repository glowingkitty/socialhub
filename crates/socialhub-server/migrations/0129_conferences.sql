-- Conferences: event venue spaces, parent events with imported sub-events
-- (docs/specs/conference-schedules.md).
ALTER TABLE spaces
    ADD COLUMN kind TEXT NOT NULL DEFAULT 'community' CHECK (kind IN ('community','venue')),
    ADD COLUMN active_from TIMESTAMPTZ,
    ADD COLUMN active_until TIMESTAMPTZ,
    ADD CONSTRAINT space_venue_window CHECK (kind = 'community' OR (active_from IS NOT NULL AND active_until IS NOT NULL AND active_until > active_from));

CREATE TABLE conferences (
    id TEXT PRIMARY KEY,
    config JSONB NOT NULL,
    event_id VARCHAR(36) NOT NULL REFERENCES community_events(id) ON DELETE CASCADE,
    space_id TEXT NOT NULL REFERENCES spaces(id) ON DELETE CASCADE,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE conference_feeds (
    conference_id TEXT NOT NULL REFERENCES conferences(id) ON DELETE CASCADE,
    feed_id TEXT NOT NULL,
    last_attempt_at TIMESTAMPTZ,
    last_success_at TIMESTAMPTZ,
    etag TEXT,
    last_modified TEXT,
    last_status TEXT,
    last_error TEXT,
    items INTEGER NOT NULL DEFAULT 0,
    PRIMARY KEY (conference_id, feed_id)
);

ALTER TABLE community_events
    ADD COLUMN parent_id VARCHAR(36) REFERENCES community_events(id) ON DELETE CASCADE,
    ADD COLUMN conference_id TEXT,
    ADD COLUMN feed_id TEXT,
    ADD COLUMN external_id TEXT,
    ADD COLUMN ticket_required BOOLEAN NOT NULL DEFAULT false,
    ADD COLUMN room TEXT,
    ADD COLUMN scheduled BOOLEAN NOT NULL DEFAULT true,
    ADD COLUMN cancelled_at TIMESTAMPTZ,
    ADD COLUMN revision INTEGER NOT NULL DEFAULT 0,
    ADD COLUMN last_change JSONB,
    ADD COLUMN last_change_at TIMESTAMPTZ,
    ADD COLUMN content_hash TEXT,
    ADD COLUMN moderation_hash TEXT,
    ADD COLUMN moderation_state TEXT NOT NULL DEFAULT 'allowed' CHECK (moderation_state IN ('allowed','pending','held')),
    ADD COLUMN search_text TEXT NOT NULL DEFAULT '';

CREATE UNIQUE INDEX community_events_feed_item ON community_events (conference_id, feed_id, external_id)
    WHERE external_id IS NOT NULL;
CREATE INDEX community_events_children ON community_events (parent_id, starts_at) WHERE parent_id IS NOT NULL;
CREATE INDEX community_events_feed ON community_events (conference_id, feed_id) WHERE feed_id IS NOT NULL;

-- Search text of events that do not come from a feed (feeds write their own).
CREATE FUNCTION community_event_search_text() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF NEW.feed_id IS NULL THEN
        NEW.search_text := lower(coalesce(NEW.payload->>'title','') || ' ' || coalesce(NEW.payload->>'text','') || ' ' ||
                                 coalesce(NEW.payload->'place'->>'label',''));
    END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER community_events_search_text BEFORE INSERT OR UPDATE OF payload ON community_events
    FOR EACH ROW EXECUTE FUNCTION community_event_search_text();
UPDATE community_events SET payload = payload;
