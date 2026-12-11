CREATE TABLE profile_photo_questions (
    check_id VARCHAR(36) NOT NULL REFERENCES image_checks(id) ON DELETE CASCADE,
    subject_id VARCHAR(36) NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    voter_id VARCHAR(36) NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    due_at TIMESTAMPTZ NOT NULL,
    notified_at TIMESTAMPTZ,
    answer BOOLEAN,
    PRIMARY KEY (check_id, voter_id),
    CHECK (subject_id <> voter_id)
);

CREATE INDEX profile_photo_questions_due ON profile_photo_questions (due_at) WHERE notified_at IS NULL;
CREATE INDEX profile_photo_questions_voter ON profile_photo_questions (voter_id, subject_id);

CREATE INDEX qr_meetings_from ON connection_requests (sender_id, recipient_id)
    WHERE state = 'accepted' AND (via = 'qr' OR (via IS NULL AND code_expires_at IS NOT NULL));
CREATE INDEX qr_meetings_to ON connection_requests (recipient_id, sender_id)
    WHERE state = 'accepted' AND (via = 'qr' OR (via IS NULL AND code_expires_at IS NOT NULL));

WITH qr AS (
    SELECT sender_id, recipient_id, coalesce(decided_at,created_at) AS met
    FROM connection_requests
    WHERE state='accepted' AND (via='qr' OR (via IS NULL AND code_expires_at IS NOT NULL))
), meetings AS (
    SELECT sender_id AS subject, recipient_id AS peer, met FROM qr
    UNION ALL SELECT recipient_id, sender_id, met FROM qr
), ranked AS (
    SELECT subject, peer, row_number() OVER (PARTITION BY subject ORDER BY min(met),peer) AS position
    FROM meetings WHERE subject<>peer GROUP BY subject,peer
)
INSERT INTO profile_photo_questions(check_id,subject_id,voter_id,due_at)
SELECT p.check_id,r.subject,r.peer,now()+interval '12 hours'+random()*interval '60 hours'
FROM ranked r JOIN profile_images p ON p.account_id=r.subject AND p.kind='private'
JOIN connections c ON c.owner_id=r.subject AND c.peer_id=r.peer AND c.active
WHERE r.position<=5;
