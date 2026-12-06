-- AI-generated checks that could not run because Sightengine was down, out of quota or slow
-- (docs/specs/trust-moderation.md "When Sightengine is down"). The post or picture is accepted
-- at once; the worker checks these again with back-off and updates the label afterwards.
-- No content: only which post media item or profile picture to look at, and the fingerprint of
-- exactly the media that was accepted (an edit or a new picture makes the entry stale).
CREATE TABLE ai_recheck_queue (
    id BIGSERIAL PRIMARY KEY,
    -- 'post' (target: post id, item: media index, fingerprint: ai_fingerprint of the manifest)
    -- or 'profile_image' (target: account id, item: 'public' or 'background', fingerprint: check id).
    kind VARCHAR(16) NOT NULL,
    target_id VARCHAR(64) NOT NULL,
    item VARCHAR(64) NOT NULL,
    fingerprint TEXT NOT NULL,
    -- pending | done | stale (edited, replaced or deleted meanwhile) | expired (never checked)
    status VARCHAR(16) NOT NULL DEFAULT 'pending',
    attempts INT NOT NULL DEFAULT 0,
    next_attempt_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    problem VARCHAR(64),
    ai BOOLEAN,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    done_at TIMESTAMPTZ,
    UNIQUE (kind, target_id, item, fingerprint)
);
CREATE INDEX ai_recheck_queue_due ON ai_recheck_queue (next_attempt_at) WHERE status = 'pending';

-- Set when a provider that had been reported down answers again: the recovery email waits until
-- the queue it left behind is worked off, so it can say how many items were checked.
ALTER TABLE provider_status ADD COLUMN recovery_due_since TIMESTAMPTZ;
