ALTER TABLE event_index ADD COLUMN space_id TEXT REFERENCES spaces(id) ON DELETE SET NULL;
ALTER TABLE community_events ADD COLUMN space_id TEXT REFERENCES spaces(id) ON DELETE SET NULL;
CREATE INDEX event_index_at_space ON event_index (space_id, starts_at) WHERE space_id IS NOT NULL;
CREATE INDEX community_events_at_space ON community_events (space_id, starts_at) WHERE space_id IS NOT NULL;

-- OSM identity includes the element type. Sources also cover catalog rows whose
-- primary source is the venue's website.
CREATE FUNCTION space_osm_identity(source_url TEXT) RETURNS TEXT LANGUAGE sql IMMUTABLE AS $$
    SELECT (regexp_match(source_url, '^https://(?:www[.])?openstreetmap[.]org/((?:node|way|relation)/[1-9][0-9]*)/?$'))[1]
$$;

CREATE FUNCTION space_match_text(value TEXT) RETURNS TEXT LANGUAGE sql STABLE AS $$
    SELECT NULLIF(regexp_replace(lower(
        CASE WHEN current_setting('server_encoding') = 'UTF8' THEN normalize(value, NFKC) ELSE value END
    ), '[^[:alnum:]]', '', 'g'), '')
$$;

-- Require a unique match within 75 m. Exact identifiers outrank text and distance.
-- Attendee-only and online locations must never link on public pages.
CREATE FUNCTION event_space(place JSONB) RETURNS TEXT LANGUAGE plpgsql STABLE AS $$
DECLARE
    osm TEXT := place->>'osm_id';
    latitude DOUBLE PRECISION;
    longitude DOUBLE PRECISION;
    event_label TEXT := space_match_text(place->>'label');
    event_address TEXT := space_match_text(place->>'address');
    matches TEXT[];
BEGIN
    IF place IS NULL OR place->>'visibility' = 'attendees' THEN
        RETURN NULL;
    END IF;
    IF place ? 'space_id' THEN
        RETURN (SELECT id FROM spaces WHERE id = place->>'space_id');
    END IF;
    IF osm IS NOT NULL THEN
        SELECT array_agg(s.id) INTO matches FROM spaces s
        WHERE space_osm_identity(s.source_url) = osm OR EXISTS (
            SELECT 1 FROM jsonb_array_elements(s.sources) c WHERE space_osm_identity(c->>'url') = osm
        );
        IF cardinality(matches) = 1 THEN RETURN matches[1]; END IF;
    END IF;
    IF jsonb_typeof(place->'lat_e6') IS DISTINCT FROM 'number'
       OR jsonb_typeof(place->'lon_e6') IS DISTINCT FROM 'number' THEN
        RETURN NULL;
    END IF;
    latitude := (place->>'lat_e6')::DOUBLE PRECISION;
    longitude := (place->>'lon_e6')::DOUBLE PRECISION;
    SELECT array_agg(s.id) INTO matches FROM spaces s
    WHERE s.lat_e6 BETWEEN latitude - 675 AND latitude + 675
      AND (space_match_text(s.title) = event_label OR space_match_text(s.address) = event_address)
      AND power(sin(radians((s.lat_e6 - latitude) / 2e6)), 2) +
          cos(radians(latitude / 1e6)) * cos(radians(s.lat_e6 / 1e6)) *
          power(sin(radians((s.lon_e6 - longitude) / 2e6)), 2)
          <= power(sin(75.0 / (2 * 6371000)), 2);
    IF cardinality(matches) = 1 THEN RETURN matches[1]; END IF;
    RETURN NULL;
END;
$$;

CREATE FUNCTION refresh_event_spaces() RETURNS VOID LANGUAGE plpgsql AS $$
BEGIN
    UPDATE event_index i SET space_id = event_space(p.payload::jsonb->'place')
    FROM posts p WHERE p.id = i.post_id AND p.visibility = 'public';
    UPDATE community_events SET space_id = event_space(payload->'place');
END;
$$;

SELECT refresh_event_spaces();
