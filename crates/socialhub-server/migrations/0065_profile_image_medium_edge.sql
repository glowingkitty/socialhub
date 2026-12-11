-- Short edge in pixels of a public profile picture's medium size (docs/specs/profile-images.md
-- "Sizes"). NULL: not measured yet (two-size pictures and pictures saved while medium was
-- ≈640 px); the backfill worker gives those the current medium (≈1024 px) and records it.
ALTER TABLE profile_images ADD COLUMN IF NOT EXISTS medium_edge INTEGER;
