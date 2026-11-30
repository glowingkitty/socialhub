-- Profile backgrounds (docs/specs/profile-images.md "Backgrounds"): the same checked pipeline as
-- profile images, with two more kinds ("background", "private_background"), so the kind
-- columns grow. A public background keeps its visible areas (header and card crops) beside it;
-- a private background's crops travel only in the encrypted record and peer cards.
ALTER TABLE image_checks ALTER COLUMN kind TYPE VARCHAR(24);
ALTER TABLE profile_images ALTER COLUMN kind TYPE VARCHAR(24);
ALTER TABLE profile_images ADD COLUMN IF NOT EXISTS crop JSONB;
