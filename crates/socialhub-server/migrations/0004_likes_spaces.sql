-- Post likes (readers who can open the post body) and Spaces: public places people meet at,
-- like makerspaces and community gardens, with per-account saves.
CREATE TABLE IF NOT EXISTS post_likes (
    post_id TEXT NOT NULL REFERENCES posts (id) ON DELETE CASCADE,
    account_id TEXT NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (post_id, account_id)
);
CREATE INDEX IF NOT EXISTS post_likes_account ON post_likes (account_id);

CREATE TABLE IF NOT EXISTS spaces (
    id TEXT PRIMARY KEY,
    owner_id TEXT NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
    title TEXT NOT NULL,
    category TEXT NOT NULL DEFAULT '',
    description TEXT NOT NULL DEFAULT '',
    address TEXT,
    hours TEXT,
    city TEXT,
    lat_e6 BIGINT,
    lon_e6 BIGINT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CHECK (lat_e6 IS NULL OR lat_e6 BETWEEN -90000000 AND 90000000),
    CHECK (lon_e6 IS NULL OR lon_e6 BETWEEN -180000000 AND 180000000)
);
CREATE INDEX IF NOT EXISTS spaces_city ON spaces (lower(city));

CREATE TABLE IF NOT EXISTS space_saves (
    space_id TEXT NOT NULL REFERENCES spaces (id) ON DELETE CASCADE,
    account_id TEXT NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (space_id, account_id)
);
