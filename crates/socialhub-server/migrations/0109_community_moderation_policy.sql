CREATE TABLE community_moderation_policies (
    community_id TEXT PRIMARY KEY REFERENCES spaces(id) ON DELETE CASCADE,
    enabled BOOLEAN NOT NULL DEFAULT true,
    moderators_only BOOLEAN NOT NULL DEFAULT false,
    messages_per_minute INTEGER NOT NULL DEFAULT 20 CHECK (messages_per_minute BETWEEN 1 AND 60)
);
