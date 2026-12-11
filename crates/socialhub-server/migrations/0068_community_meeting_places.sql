-- Keep existing space IDs and saves. A distinct city/address pair identifies a meeting place.
CREATE FUNCTION community_place_key(address TEXT, city TEXT) RETURNS TEXT
LANGUAGE SQL IMMUTABLE PARALLEL SAFE AS $$
    SELECT lower(regexp_replace(btrim(coalesce(city, '')), '\s+', ' ', 'g')) || E'\n' ||
           lower(regexp_replace(btrim(address), '\s+', ' ', 'g'))
$$;

CREATE TABLE community_meeting_places (
    community_id TEXT NOT NULL REFERENCES spaces(id) ON DELETE CASCADE,
    place_key TEXT NOT NULL,
    address TEXT NOT NULL,
    city TEXT,
    lat_e6 BIGINT CHECK (lat_e6 BETWEEN -90000000 AND 90000000),
    lon_e6 BIGINT CHECK (lon_e6 BETWEEN -180000000 AND 180000000),
    is_primary BOOLEAN NOT NULL DEFAULT false,
    PRIMARY KEY (community_id, place_key)
);
CREATE INDEX community_meeting_places_by_place ON community_meeting_places(place_key);

INSERT INTO community_meeting_places(community_id, place_key, address, city, lat_e6, lon_e6, is_primary)
SELECT id, community_place_key(address, city), address, city, lat_e6, lon_e6, true
FROM spaces WHERE btrim(address) <> '';

-- Legacy clients and catalog refreshes keep writing the first address to spaces.
CREATE FUNCTION sync_community_primary_place() RETURNS TRIGGER LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'UPDATE' THEN
        DELETE FROM community_meeting_places WHERE community_id = NEW.id AND is_primary;
    END IF;
    IF btrim(NEW.address) <> '' THEN
        INSERT INTO community_meeting_places(community_id, place_key, address, city, lat_e6, lon_e6, is_primary)
        VALUES (NEW.id, community_place_key(NEW.address, NEW.city), NEW.address, NEW.city, NEW.lat_e6, NEW.lon_e6, true)
        ON CONFLICT(community_id, place_key) DO UPDATE SET
          address = excluded.address, city = excluded.city, lat_e6 = excluded.lat_e6,
          lon_e6 = excluded.lon_e6, is_primary = true;
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER spaces_sync_community_primary_place
AFTER INSERT OR UPDATE OF address, city, lat_e6, lon_e6 ON spaces
FOR EACH ROW EXECUTE FUNCTION sync_community_primary_place();
