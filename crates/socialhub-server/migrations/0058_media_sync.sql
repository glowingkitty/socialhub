-- Media sync (docs/specs/media-sync.md): the server only relays chat media. Devices register
-- themselves and acknowledge each object once it is stored on the device; an object is deleted
-- once every counting device of every member has it, at the latest after 30 days.
CREATE TABLE IF NOT EXISTS media_devices (
	account_id VARCHAR(36) NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
	device_id VARCHAR(36) NOT NULL,
	native BOOLEAN NOT NULL,
	first_seen TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT now(),
	last_seen TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT now(),
	PRIMARY KEY (account_id, device_id)
);
CREATE TABLE IF NOT EXISTS media_acks (
	object_id VARCHAR(36) NOT NULL REFERENCES media_objects (id) ON DELETE CASCADE,
	account_id VARCHAR(36) NOT NULL REFERENCES accounts (id) ON DELETE CASCADE,
	device_id VARCHAR(36) NOT NULL,
	acked_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT now(),
	PRIMARY KEY (object_id, account_id, device_id)
);
-- The uploading device (counts as acknowledged) and, for an own-device copy, the one device it is for.
ALTER TABLE media_objects ADD COLUMN IF NOT EXISTS owner_device VARCHAR(36);
ALTER TABLE media_objects ADD COLUMN IF NOT EXISTS for_device VARCHAR(36);
-- Chat media still on the server under the old 7-day rule now gets the 30-day maximum (not
-- view-once or timed media, and not disappearing-message media with a shorter hint).
UPDATE media_objects m SET expires_at = m.created_at + interval '30 days'
 WHERE m.purpose IN ('chat', 'chat_file') AND m.status IN ('ready', 'uploading')
   AND m.expires_at > now()
   AND m.expires_at BETWEEN m.created_at + interval '7 days' - interval '1 minute'
                        AND m.created_at + interval '7 days' + interval '1 minute'
   AND NOT EXISTS (SELECT 1 FROM chat_media_retirement_objects o WHERE o.object_id = m.id);
