-- Minimal legal kit (owner decision 7 Dec 2026, docs/legal/README.md "Operations").
--
-- 1. Moderator audit log: one append-only row per operator action through the server CLI
--    (decisions, strike removals, suspensions, CSAM report marking, reading report evidence or
--    rejected media, legal holds, data requests and removal orders). Who (the operator's name),
--    what, which ids, the reason and when. Never content. Rows can't be changed; they can only
--    be deleted by retention after `retain_until` (at least one year, longer while the account
--    is suspended or held; crates/socialhub-server/src/audit.rs).
CREATE TABLE IF NOT EXISTS moderator_audit (
    id BIGSERIAL PRIMARY KEY,
    at TIMESTAMPTZ NOT NULL DEFAULT now(),
    operator TEXT NOT NULL CHECK (length(btrim(operator)) BETWEEN 1 AND 80),
    action VARCHAR(40) NOT NULL,
    -- post | report | appeal | notice | strike | account | csam_report | rejected_post | queue | order
    target_kind VARCHAR(16) NOT NULL DEFAULT '',
    target_id TEXT NOT NULL DEFAULT '',
    -- The account the action is about, when there is one (for holds, appeals and retention).
    account_id VARCHAR(36),
    reason TEXT NOT NULL DEFAULT '',
    -- What changed (counts, statuses, an order reference); never content.
    detail JSONB NOT NULL DEFAULT '{}'::jsonb,
    retain_until TIMESTAMPTZ NOT NULL DEFAULT now() + interval '1 year'
);
CREATE INDEX IF NOT EXISTS ix_moderator_audit_at ON moderator_audit (at);
CREATE INDEX IF NOT EXISTS ix_moderator_audit_account ON moderator_audit (account_id, at);

CREATE OR REPLACE FUNCTION moderator_audit_append_only() RETURNS trigger AS $$
BEGIN
    IF TG_OP = 'UPDATE' THEN
        RAISE EXCEPTION 'moderator_audit is append-only';
    END IF;
    IF OLD.retain_until > now() THEN
        RAISE EXCEPTION 'moderator_audit rows are kept until %', OLD.retain_until;
    END IF;
    RETURN OLD;
END;
$$ LANGUAGE plpgsql;
DROP TRIGGER IF EXISTS moderator_audit_append_only ON moderator_audit;
CREATE TRIGGER moderator_audit_append_only BEFORE UPDATE OR DELETE ON moderator_audit
    FOR EACH ROW EXECUTE FUNCTION moderator_audit_append_only();

-- 2. Legal hold: set only on a valid order for a named account (docs/legal/data-requests.md).
--    While it is active, retention jobs keep the account's existing server data; nothing new is
--    collected. The account id is not a foreign key: the hold outlives an account deletion.
CREATE TABLE IF NOT EXISTS legal_holds (
    account_id VARCHAR(36) PRIMARY KEY,
    order_reference TEXT NOT NULL CHECK (length(btrim(order_reference)) > 0),
    set_by TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    expires_at TIMESTAMPTZ NOT NULL
);
-- What an account deletion would have removed while a hold was active: the same rows as the
-- person's own export, kept until the hold ends.
CREATE TABLE IF NOT EXISTS legal_hold_preserved (
    id BIGSERIAL PRIMARY KEY,
    account_id VARCHAR(36) NOT NULL,
    preserved_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    rows JSONB NOT NULL
);
CREATE INDEX IF NOT EXISTS ix_legal_hold_preserved_account ON legal_hold_preserved (account_id);
-- Storage objects of a deleted held account: not deleted until the hold ends.
CREATE TABLE IF NOT EXISTS legal_hold_objects (
    key TEXT PRIMARY KEY,
    account_id VARCHAR(36) NOT NULL
);

-- 3. Yearly transparency counts (no personal data): numbers only, kept after the rows they
--    count are deleted by retention. Triggers count new rows; `socialhub-server legal
--    transparency --year YYYY` prints them.
CREATE TABLE IF NOT EXISTS transparency_counts (
    year INTEGER NOT NULL,
    metric VARCHAR(48) NOT NULL,
    n BIGINT NOT NULL DEFAULT 0,
    PRIMARY KEY (year, metric)
);
CREATE OR REPLACE FUNCTION transparency_bump(metric TEXT) RETURNS void AS $$
    INSERT INTO transparency_counts(year, metric, n)
    VALUES (extract(year FROM now() AT TIME ZONE 'UTC')::int, metric, 1)
    ON CONFLICT (year, metric) DO UPDATE SET n = transparency_counts.n + 1;
$$ LANGUAGE sql;

CREATE OR REPLACE FUNCTION transparency_count() RETURNS trigger AS $$
BEGIN
    IF TG_TABLE_NAME = 'reports' THEN
        IF TG_OP = 'INSERT' THEN
            PERFORM transparency_bump('reports');
            PERFORM transparency_bump('reports.' || NEW.target_kind);
        ELSIF OLD.decided_at IS NULL AND NEW.decided_at IS NOT NULL THEN
            PERFORM transparency_bump('report_decisions.'
                || CASE WHEN NEW.decision->>'by' = 'person' THEN 'person' ELSE 'automated' END);
            PERFORM transparency_bump('report_outcomes.' || NEW.status);
        END IF;
    ELSIF TG_TABLE_NAME = 'strikes' THEN
        IF TG_OP = 'INSERT' THEN
            PERFORM transparency_bump('strikes');
        ELSIF OLD.revoked_at IS NULL AND NEW.revoked_at IS NOT NULL THEN
            PERFORM transparency_bump('strikes_removed');
        END IF;
    ELSIF TG_TABLE_NAME = 'account_restrictions' THEN
        IF (NEW.suspended_until IS NOT NULL AND NEW.suspended_until > now()
                AND (TG_OP = 'INSERT' OR OLD.suspended_until IS NULL OR OLD.suspended_until <= now()))
           OR (NEW.review_required AND (TG_OP = 'INSERT' OR NOT OLD.review_required)) THEN
            PERFORM transparency_bump('suspensions');
        END IF;
    ELSIF TG_TABLE_NAME = 'appeals' THEN
        IF TG_OP = 'INSERT' THEN
            PERFORM transparency_bump('appeals');
        ELSIF OLD.status = 'open' AND NEW.status <> 'open' THEN
            PERFORM transparency_bump('appeals.' || NEW.status);
        END IF;
    ELSIF TG_TABLE_NAME = 'csam_reports' THEN
        IF TG_OP = 'INSERT' THEN
            PERFORM transparency_bump('csam_records');
        ELSIF OLD.reported_at IS NULL AND NEW.reported_at IS NOT NULL THEN
            PERFORM transparency_bump('csam_reported');
        END IF;
    ELSIF TG_TABLE_NAME = 'removal_notices' THEN
        IF TG_OP = 'INSERT' THEN
            PERFORM transparency_bump('removal_requests');
        ELSIF OLD.status = 'open' AND NEW.status <> 'open' THEN
            PERFORM transparency_bump('removal_requests.' || NEW.status);
        END IF;
    ELSIF TG_TABLE_NAME = 'moderation_notices' THEN
        PERFORM transparency_bump('notices');
    ELSIF TG_TABLE_NAME = 'rejected_attempts' THEN
        PERFORM transparency_bump('rejected_before_publishing');
    ELSIF TG_TABLE_NAME = 'moderator_audit' THEN
        IF NEW.action IN ('data_request', 'removal_order', 'legal_hold_set', 'decide') THEN
            PERFORM transparency_bump(NEW.action);
        END IF;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DO $$
DECLARE t TEXT;
BEGIN
    FOREACH t IN ARRAY ARRAY['reports', 'strikes', 'account_restrictions', 'appeals', 'csam_reports', 'removal_notices']
    LOOP
        EXECUTE format('DROP TRIGGER IF EXISTS transparency_count ON %I', t);
        EXECUTE format('CREATE TRIGGER transparency_count AFTER INSERT OR UPDATE ON %I FOR EACH ROW EXECUTE FUNCTION transparency_count()', t);
    END LOOP;
    FOREACH t IN ARRAY ARRAY['moderation_notices', 'rejected_attempts', 'moderator_audit']
    LOOP
        EXECUTE format('DROP TRIGGER IF EXISTS transparency_count ON %I', t);
        EXECUTE format('CREATE TRIGGER transparency_count AFTER INSERT ON %I FOR EACH ROW EXECUTE FUNCTION transparency_count()', t);
    END LOOP;
END $$;

-- Counts from before this migration, from the rows retention has kept (a lower bound).
INSERT INTO transparency_counts(year, metric, n)
SELECT year, metric, n FROM (
    SELECT extract(year FROM created_at)::int AS year, 'reports' AS metric, count(*) AS n FROM reports GROUP BY 1
    UNION ALL SELECT extract(year FROM created_at)::int, 'reports.' || target_kind, count(*) FROM reports GROUP BY 1, 2
    UNION ALL SELECT extract(year FROM decided_at)::int, 'report_decisions.' || CASE WHEN decision->>'by' = 'person' THEN 'person' ELSE 'automated' END, count(*) FROM reports WHERE decided_at IS NOT NULL GROUP BY 1, 2
    UNION ALL SELECT extract(year FROM created_at)::int, 'strikes', count(*) FROM strikes GROUP BY 1
    UNION ALL SELECT extract(year FROM created_at)::int, 'appeals', count(*) FROM appeals GROUP BY 1
    UNION ALL SELECT extract(year FROM created_at)::int, 'csam_records', count(*) FROM csam_reports GROUP BY 1
    UNION ALL SELECT extract(year FROM created_at)::int, 'notices', count(*) FROM moderation_notices GROUP BY 1
    UNION ALL SELECT extract(year FROM created_at)::int, 'removal_requests', count(*) FROM removal_notices GROUP BY 1
    UNION ALL SELECT extract(year FROM created_at)::int, 'rejected_before_publishing', count(*) FROM rejected_attempts GROUP BY 1
) counts
ON CONFLICT (year, metric) DO NOTHING;
