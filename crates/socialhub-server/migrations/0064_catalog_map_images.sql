-- Shared raster snapshots, addressed by public tile rather than event or account.
CREATE TABLE catalog_map_images (
    tile_key BIGINT PRIMARY KEY,
    png BYTEA NOT NULL
);
