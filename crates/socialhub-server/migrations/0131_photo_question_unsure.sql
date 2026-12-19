-- Peer photo questions (docs/specs/profile-verification.md): "Not sure" closes a question
-- without a vote. `notified_at` now means "offered to the voter's devices" (at most one a week
-- per voter; the device decides when to show it).
ALTER TABLE profile_photo_questions ADD COLUMN unsure_at TIMESTAMPTZ;
CREATE INDEX profile_photo_questions_offered ON profile_photo_questions (voter_id, notified_at)
    WHERE notified_at IS NOT NULL;
