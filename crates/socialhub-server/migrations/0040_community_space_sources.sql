-- Community space listings from open directories (docs/reports/community-spaces-europe.md):
-- the primary source's licence, every contributing source (name, url, licence) for the
-- attribution shown in the apps, the official website and the ISO country code.
ALTER TABLE spaces ADD COLUMN IF NOT EXISTS source_licence TEXT;
ALTER TABLE spaces ADD COLUMN IF NOT EXISTS sources JSONB NOT NULL DEFAULT '[]';
ALTER TABLE spaces ADD COLUMN IF NOT EXISTS website TEXT;
ALTER TABLE spaces ADD COLUMN IF NOT EXISTS country TEXT;
CREATE INDEX IF NOT EXISTS spaces_position ON spaces (lat_e6, lon_e6);
