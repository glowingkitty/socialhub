ALTER TABLE spaces ALTER COLUMN owner_id DROP NOT NULL;
ALTER TABLE spaces ADD COLUMN source_name TEXT;
ALTER TABLE spaces ADD COLUMN source_url TEXT;
ALTER TABLE spaces ADD CONSTRAINT space_listing_source CHECK (
    (owner_id IS NOT NULL AND source_name IS NULL AND source_url IS NULL)
    OR (owner_id IS NULL AND source_name IS NOT NULL AND source_url IS NOT NULL)
);

-- Community events come from public organizers' listings. They have no account, signature,
-- audience keys or SocialHub RSVP. Member events retain their signed posts and attendance.
CREATE TABLE community_events (
    id VARCHAR(36) PRIMARY KEY,
    source_name TEXT NOT NULL,
    source_url TEXT NOT NULL,
    starts_at TIMESTAMPTZ NOT NULL,
    ends_at TIMESTAMPTZ NOT NULL CHECK (ends_at > starts_at),
    interests TEXT[] NOT NULL DEFAULT '{}',
    payload JSONB NOT NULL
);
CREATE INDEX community_events_dates ON community_events (ends_at, starts_at);
