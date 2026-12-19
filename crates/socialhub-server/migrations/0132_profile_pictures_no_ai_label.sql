-- Profile pictures, backgrounds and group photos are never sent to an outside service (owner,
-- 19 Dec 2026): no AI-generated detection, so no AI label. Existing labels and scores go, and
-- queued AI rechecks of profile pictures are dropped.
UPDATE profile_images SET ai = false, ai_generated = NULL WHERE ai OR ai_generated IS NOT NULL;
UPDATE profile_pictures SET ai = false WHERE ai;
UPDATE image_checks
   SET result = (result - 'ai_generated' - 'explicit' - 'ai_by' - 'ai_rechecked') || '{"ai":false}'::jsonb
 WHERE kind IN ('public', 'background', 'private', 'private_background', 'group')
   AND (result ? 'ai' OR result ? 'ai_generated');
DELETE FROM ai_recheck_queue WHERE kind = 'profile_image';
