-- Public labels on a post's media, e.g. likely AI-generated (Sightengine), shown to everyone
-- who can read the post: [{"index":0,"ai_generated":0.97,"ai":true}].
ALTER TABLE posts ADD COLUMN IF NOT EXISTS labels JSONB;
