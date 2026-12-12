ALTER TABLE communities ADD COLUMN description TEXT NOT NULL DEFAULT '';
ALTER TABLE community_spaces
    ADD COLUMN approved BOOLEAN NOT NULL DEFAULT false,
    ADD COLUMN official BOOLEAN NOT NULL DEFAULT false,
    ADD CONSTRAINT community_spaces_official_approved CHECK (NOT official OR approved);

-- Retain associations where the existing community and Space share an owner. Inferred
-- address matches on other owners' Space pages never represented consent.
DELETE FROM community_spaces l USING communities c, spaces s
WHERE l.community_id=c.id AND l.space_id=s.id AND s.owner_id IS DISTINCT FROM c.owner_id;
UPDATE community_spaces l SET approved=true, official=(l.space_id IS NOT DISTINCT FROM c.legacy_space_id)
FROM communities c WHERE c.id=l.community_id;
