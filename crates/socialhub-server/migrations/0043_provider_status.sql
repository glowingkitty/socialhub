-- Health of external check providers (Sightengine, Jev, CSAM hash lookups): the last outcome,
-- since when it holds and when the owner was last alerted (docs/specs/profile-images.md
-- "Provider outages"). One row per provider; no content, only the problem and its detail.
CREATE TABLE provider_status (
    provider VARCHAR(32) PRIMARY KEY,
    ok BOOLEAN NOT NULL,
    problem VARCHAR(64),
    detail VARCHAR(500),
    since TIMESTAMPTZ NOT NULL DEFAULT now(),
    checked_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    alerted_at TIMESTAMPTZ,
    alerted_problem VARCHAR(64)
);
