-- Group chats (docs/specs/group-chats.md). The server keeps only what routing and the admin
-- rules need: that a conversation is a group, who is in it, who is an admin, and a member who
-- left until a remaining member's device removes them from the encrypted group. The name and
-- photo live only in `info`, an envelope sealed with the current epoch's archive key (no
-- plaintext); it is re-sealed on every epoch change, so a removed member cannot read a rename.
ALTER TABLE conversations ADD COLUMN IF NOT EXISTS kind VARCHAR(8) NOT NULL DEFAULT 'direct';
ALTER TABLE conversations ADD COLUMN IF NOT EXISTS info JSONB NULL;
ALTER TABLE conversations ADD COLUMN IF NOT EXISTS info_version INTEGER NOT NULL DEFAULT 0;
-- The encrypted photo's media object ids (opaque; the keys are inside `info`), so the photo is
-- kept while the group uses it and removed a day after it is replaced.
ALTER TABLE conversations ADD COLUMN IF NOT EXISTS photo_objects TEXT[] NOT NULL DEFAULT '{}';
ALTER TABLE conversations ADD COLUMN IF NOT EXISTS created_at TIMESTAMPTZ NOT NULL DEFAULT now();

ALTER TABLE conversation_members ADD COLUMN IF NOT EXISTS role VARCHAR(8) NOT NULL DEFAULT 'member';
ALTER TABLE conversation_members ADD COLUMN IF NOT EXISTS joined_at TIMESTAMPTZ NOT NULL DEFAULT now();
-- Left (or was refused) but still in the live encrypted group: any remaining member's device
-- commits the removal (and a fresh epoch) before it sends, then this goes back to false.
ALTER TABLE conversation_members ADD COLUMN IF NOT EXISTS pending_removal BOOLEAN NOT NULL DEFAULT false;

-- Every existing conversation's creator is its admin.
UPDATE conversation_members m SET role='admin'
  FROM conversations c WHERE c.id=m.conversation_id AND c.owner_id=m.account_id;
CREATE INDEX IF NOT EXISTS ix_conversations_owner_created ON conversations (owner_id, created_at);
