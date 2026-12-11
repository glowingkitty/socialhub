ALTER TABLE conversations
    ADD COLUMN community_id TEXT REFERENCES spaces(id) ON DELETE CASCADE,
    ADD CONSTRAINT community_channels_are_groups CHECK (community_id IS NULL OR kind = 'group');

CREATE INDEX conversations_by_community ON conversations (community_id)
    WHERE community_id IS NOT NULL;
