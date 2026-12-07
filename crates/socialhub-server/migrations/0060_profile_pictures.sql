-- Profile picture likes and history (docs/specs/profile-picture-history.md).
--
-- One row per profile picture ever set (kind 'public' or 'private'). The current picture of a
-- kind has `retired_at` NULL; its files stay where profile_images says. When it is replaced it
-- becomes a past picture: `retired_at` is set and it keeps only its large variant (`objects`:
-- a plaintext object key, or the id of its end-to-end encrypted media object), its check id
-- (viewers verify an encrypted one against it), the AI label and who may see it (`visibility`:
-- owner, met or everyone; the default is owner).
CREATE TABLE IF NOT EXISTS profile_pictures (
    id VARCHAR(36) PRIMARY KEY,
    account_id VARCHAR(36) NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    kind VARCHAR(8) NOT NULL,
    set_at TIMESTAMPTZ NOT NULL,
    retired_at TIMESTAMPTZ,
    check_id VARCHAR(36),
    objects TEXT[] NOT NULL DEFAULT '{}',
    encrypted BOOLEAN NOT NULL DEFAULT false,
    ai BOOLEAN NOT NULL DEFAULT false,
    visibility VARCHAR(8) NOT NULL DEFAULT 'owner',
    CHECK (kind IN ('public', 'private')),
    CHECK (visibility IN ('owner', 'met', 'everyone'))
);
CREATE UNIQUE INDEX IF NOT EXISTS ux_profile_pictures_current
    ON profile_pictures (account_id, kind) WHERE retired_at IS NULL;
CREATE INDEX IF NOT EXISTS ix_profile_pictures_account ON profile_pictures (account_id, retired_at);

-- Likes: who liked which picture (the owner sees who; everyone who can see it the count).
CREATE TABLE IF NOT EXISTS profile_picture_likes (
    picture_id VARCHAR(36) NOT NULL REFERENCES profile_pictures(id) ON DELETE CASCADE,
    account_id VARCHAR(36) NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (picture_id, account_id)
);
CREATE INDEX IF NOT EXISTS ix_profile_picture_likes_account ON profile_picture_likes (account_id);

-- The pictures people have now become their first rows.
INSERT INTO profile_pictures (id, account_id, kind, set_at)
SELECT gen_random_uuid()::text, i.account_id, i.kind, i.updated_at
  FROM profile_images i
 WHERE i.kind IN ('public', 'private')
   AND NOT EXISTS (SELECT 1 FROM profile_pictures p
                    WHERE p.account_id = i.account_id AND p.kind = i.kind AND p.retired_at IS NULL);
