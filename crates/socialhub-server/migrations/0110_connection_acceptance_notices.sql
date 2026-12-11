-- Historical acceptances have no delivery receipts. Treat them as delivered so the
-- first updated launch cannot replay connections from before this feature.
ALTER TABLE connection_requests
    ADD COLUMN acceptance_notice_seen boolean NOT NULL DEFAULT true,
    ADD COLUMN acceptance_notice_owner text GENERATED ALWAYS AS (
        CASE WHEN state = 'accepted' THEN
            CASE WHEN signed_acceptance IS NOT NULL THEN sender_id
                 WHEN via IN ('qr', 'contact') THEN recipient_id END
        END
    ) STORED;

CREATE INDEX connection_acceptance_notices_pending
    ON connection_requests (acceptance_notice_owner, COALESCE(decided_at, created_at), id)
    WHERE NOT acceptance_notice_seen;
