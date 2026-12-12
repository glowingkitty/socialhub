CREATE TABLE communities (
    id TEXT PRIMARY KEY,
    title TEXT NOT NULL,
    owner_id TEXT NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    legacy_space_id TEXT UNIQUE REFERENCES spaces(id) ON DELETE SET NULL
);

CREATE TABLE community_spaces (
    community_id TEXT NOT NULL REFERENCES communities(id) ON DELETE CASCADE,
    space_id TEXT NOT NULL REFERENCES spaces(id) ON DELETE CASCADE,
    PRIMARY KEY (community_id, space_id)
);
CREATE INDEX community_spaces_by_space ON community_spaces(space_id, community_id);

-- Only existing chat-backed communities are actual groups. Catalog places retain their IDs
-- and ownership; importing a venue does not grant control over a group.
INSERT INTO communities (id, title, owner_id, legacy_space_id)
SELECT s.id, s.title, s.owner_id, s.id FROM spaces s
WHERE s.owner_id IS NOT NULL AND EXISTS (SELECT 1 FROM conversations c WHERE c.community_id=s.id);

INSERT INTO community_spaces (community_id, space_id)
SELECT id, legacy_space_id FROM communities
UNION
SELECT c.id, s.id FROM communities c
JOIN community_meeting_places p ON p.community_id=c.legacy_space_id
JOIN spaces s ON btrim(coalesce(s.address, '')) <> '' AND community_place_key(s.address,s.city)=p.place_key;
