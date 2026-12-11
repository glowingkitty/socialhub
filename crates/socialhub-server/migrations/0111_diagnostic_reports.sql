CREATE TABLE diagnostic_reports (
    id uuid PRIMARY KEY,
    received_at timestamptz NOT NULL DEFAULT now(),
    payload jsonb NOT NULL,
    fingerprint text NOT NULL,
    notified_at timestamptz,
    notify_after timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX diagnostic_reports_by_age ON diagnostic_reports (received_at, id);
CREATE INDEX diagnostic_reports_pending ON diagnostic_reports (notify_after)
    WHERE notified_at IS NULL;
