-- Real events and projects (docs/specs/events-projects.md). Both are typed root posts: they reuse
-- the signed header, audience keys, per-item content keys, media, moderation, reports and strikes
-- of posts. The old prototype `events`/`event_attendance` tables stay untouched (superseded).

-- 'post' (default), 'event' or 'project'. Feeds and post pages keep to 'post'.
ALTER TABLE posts ADD COLUMN IF NOT EXISTS kind VARCHAR(8) NOT NULL DEFAULT 'post';
-- Edits of events and projects: the signed header carries a revision counter.
ALTER TABLE posts ADD COLUMN IF NOT EXISTS revision INTEGER NOT NULL DEFAULT 0;
ALTER TABLE posts ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ;
-- While an edit of a public item waits for (or fails) its check: the published version it
-- replaces, restored when the edit is blocked. Never shown to anyone else.
ALTER TABLE posts ADD COLUMN IF NOT EXISTS previous JSONB;
CREATE INDEX IF NOT EXISTS ix_posts_kind_author ON posts (kind, author_id, sequence DESC);

-- Plain index of PUBLIC events only (time and place for the list, map and filters). Private
-- events have no row: their time and place exist only inside the encrypted payload.
CREATE TABLE IF NOT EXISTS event_index (
    post_id VARCHAR(36) PRIMARY KEY REFERENCES posts(id) ON DELETE CASCADE,
    starts_at TIMESTAMPTZ NOT NULL,
    ends_at TIMESTAMPTZ NOT NULL,
    online BOOLEAN NOT NULL DEFAULT false,
    lat_e6 INTEGER,
    lon_e6 INTEGER,
    interests TEXT[] NOT NULL DEFAULT '{}'
);
CREATE INDEX IF NOT EXISTS ix_event_index_ends ON event_index (ends_at, starts_at);

-- Curated interest ids of PUBLIC projects (filters). Private projects have none here.
CREATE TABLE IF NOT EXISTS project_index (
    post_id VARCHAR(36) PRIMARY KEY REFERENCES posts(id) ON DELETE CASCADE,
    interests TEXT[] NOT NULL DEFAULT '{}'
);

-- RSVPs. The server sees who answered (also for private events: that metadata is the price of
-- plain counts and of telling connections who goes). Strangers only ever get the counts.
CREATE TABLE IF NOT EXISTS event_rsvps (
    post_id VARCHAR(36) NOT NULL REFERENCES posts(id) ON DELETE CASCADE,
    account_id VARCHAR(36) NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    status VARCHAR(12) NOT NULL, -- going | interested | not_going
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (post_id, account_id)
);
CREATE INDEX IF NOT EXISTS ix_event_rsvps_account ON event_rsvps (account_id);

-- Private events for specifically invited connections: the item's content key sealed (HPKE) to
-- each invitee's receiving key, signed by the host. The server cannot open it.
CREATE TABLE IF NOT EXISTS post_invites (
    post_id VARCHAR(36) NOT NULL REFERENCES posts(id) ON DELETE CASCADE,
    recipient_id VARCHAR(36) NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    packet JSONB NOT NULL,
    signature VARCHAR(128) NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (post_id, recipient_id)
);
CREATE INDEX IF NOT EXISTS ix_post_invites_recipient ON post_invites (recipient_id);

-- In-app banners: invited, changed (time/place/details edited) and cancelled. Only the id and
-- the kind; the client reads the title from the event itself (cancelled: public title only).
CREATE TABLE IF NOT EXISTS item_notices (
    id VARCHAR(36) PRIMARY KEY,
    account_id VARCHAR(36) NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    post_id VARCHAR(36) NOT NULL,
    kind VARCHAR(12) NOT NULL, -- invited | changed | cancelled
    title VARCHAR(200),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    seen_at TIMESTAMPTZ
);
CREATE INDEX IF NOT EXISTS ix_item_notices_account ON item_notices (account_id, created_at DESC);
