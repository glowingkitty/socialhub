-- Guests are created with share_met_history=false, and signing up in place (guest → account) kept
-- it, so a signed-up former guest silently did not share earlier met posts with new connections
-- (docs/specs/posting.md "Connecting": on by default). Signup now turns it on; this heals the
-- accounts that signed up before: the account default, and their active connections get every met
-- version again (exactly what activate_connection gives with history on). The apps had no switch
-- for it, so no account chose "off" itself.
WITH healed AS (
    UPDATE accounts SET share_met_history = true
    WHERE device_origin AND email IS NOT NULL AND NOT share_met_history
    RETURNING id
)
UPDATE connections SET min_met_version = 1
WHERE active AND min_met_version > 1 AND owner_id IN (SELECT id FROM healed);
