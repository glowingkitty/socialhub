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
