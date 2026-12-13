-- The independent check of a public post's audio clip (docs/specs/posting.md "Audio clips"; owner
-- decision 13 Dec 2026). The author's on-device transcript can be edited or faked by a modified
-- client, so the server transcribes the public clip itself with a small local model and checks
-- that text. Nothing audio-derived is kept: the manifest (needed to read the clip) is cleared and
-- the text is dropped as soon as the verdict exists. Only the verdict and the job's resource use
-- (for capacity planning) remain. One row per uploaded clip object.
CREATE TABLE audio_moderation (
    object_id VARCHAR(64) PRIMARY KEY,
    -- queued | working | done
    status VARCHAR(16) NOT NULL DEFAULT 'queued',
    -- The public clip's manifest (its key is public like the post), cleared once done.
    manifest JSONB,
    -- Posts waiting for this verdict (checked again as soon as it exists).
    post_ids TEXT[] NOT NULL DEFAULT '{}',
    attempts INT NOT NULL DEFAULT 0,
    next_attempt_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    started_at TIMESTAMPTZ,
    -- The moderation verdict (moderation::Verdict), never the transcript.
    verdict JSONB,
    problem VARCHAR(64),
    -- Resource use of the transcription: audio length, wall time, CPU time and peak memory.
    audio_ms INT,
    wall_ms INT,
    cpu_ms INT,
    max_rss_kb INT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    done_at TIMESTAMPTZ
);
CREATE INDEX audio_moderation_due ON audio_moderation (next_attempt_at) WHERE status <> 'done';
