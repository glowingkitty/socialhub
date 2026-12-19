-- Every in-person event happens at an existing space (docs/specs/events-projects.md "Spaces").
-- Existing events are matched to spaces once more (id, OSM identity, or a unique name/address
-- match within 75 m); the ones that still have no space are listed in this view for review.
SELECT refresh_event_spaces();

CREATE VIEW events_without_space AS
SELECT 'member'::text AS source, p.id AS event_id, p.author_id,
       p.payload::jsonb->>'title' AS title,
       p.payload::jsonb->'place'->>'label' AS place_label,
       p.payload::jsonb->'place'->>'address' AS place_address,
       i.starts_at
FROM posts p JOIN event_index i ON i.post_id = p.id
WHERE p.kind = 'event' AND p.visibility = 'public' AND i.space_id IS NULL AND NOT i.online
  AND COALESCE(p.payload::jsonb->'place'->>'visibility', 'everyone') <> 'attendees'
UNION ALL
SELECT 'catalog', c.id::text, NULL, c.payload::jsonb->>'title',
       c.payload::jsonb->'place'->>'label', c.payload::jsonb->'place'->>'address', c.starts_at
FROM community_events c
WHERE c.space_id IS NULL AND c.payload::jsonb ? 'place';
