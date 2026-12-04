ALTER TABLE device_pairs ADD COLUMN match_code text;
CREATE INDEX device_pairs_match_code ON device_pairs (match_code) WHERE NOT claimed;
