//! Moderator audit log (owner decision 7 Dec 2026, docs/legal/README.md "Operations").
//!
//! Every operator action through the server CLI goes through the functions here: they check
//! that an operator is named (and, for decisions, that a reason is given), run the action and
//! write one append-only `moderator_audit` row: who, what, which ids, the reason and when.
//! Reading report evidence (`moderation queue`), an account's rejected posts
//! (`moderation account`) or decrypting rejected media (`moderation rejected-media`) is logged
//! before anything is shown. Rows never hold content.
//!
//! The person a decision is about sees that a person decided and when (the appeal's
//! `decided_at`), never who: the operator name stays in this log.
//!
//! Retention: at least [`RETAIN_DAYS`] (longer than the six-month DSA Art. 20 complaint window
//! and the decided-report retention), and as long as the account it is about is suspended or
//! under a legal hold ([`expire`]). A database trigger refuses updates and early deletes.
use crate::state::AppState;
use serde_json::{json, Value};
use sqlx::PgConnection;

/// Minimum retention of an audit row.
pub const RETAIN_DAYS: i64 = 365;
/// The environment variable that names the operator when `--operator` is not given.
pub const OPERATOR_ENV: &str = "SOCIALHUB_OPERATOR";

/// The person running a CLI action: a name or handle, never empty.
#[derive(Clone, Debug)]
pub struct Operator(String);

impl Operator {
    pub fn new(name: &str) -> anyhow::Result<Self> {
        let name = name.trim();
        anyhow::ensure!(
            !name.is_empty(),
            "name the operator: --operator NAME or {OPERATOR_ENV}=NAME (it goes into the moderator audit log)"
        );
        anyhow::ensure!(
            name.chars().count() <= 80 && !name.chars().any(char::is_control),
            "the operator name must be at most 80 characters without control characters"
        );
        Ok(Self(name.to_owned()))
    }
    /// `--operator`, else [`OPERATOR_ENV`].
    pub fn from_flag_or_env(flag: Option<&str>) -> anyhow::Result<Self> {
        let env = std::env::var(OPERATOR_ENV).unwrap_or_default();
        Self::new(flag.unwrap_or(&env))
    }
    pub fn name(&self) -> &str {
        &self.0
    }
}

/// A required reason: trimmed, not empty, at most 2,000 characters.
pub fn reason(text: &str) -> anyhow::Result<&str> {
    let text = text.trim();
    anyhow::ensure!(
        !text.is_empty(),
        "give a reason (--reason): it goes into the moderator audit log"
    );
    anyhow::ensure!(
        text.chars().count() <= 2000,
        "the reason must be at most 2,000 characters"
    );
    Ok(text)
}

/// One audit row.
pub struct Entry<'a> {
    pub action: &'a str,
    pub target_kind: &'a str,
    pub target_id: &'a str,
    pub account_id: Option<&'a str>,
    pub reason: &'a str,
    pub detail: Value,
}

/// Write one row; returns its id.
pub async fn record(c: &mut PgConnection, op: &Operator, e: Entry<'_>) -> anyhow::Result<i64> {
    Ok(sqlx::query_scalar(
        "INSERT INTO moderator_audit(operator,action,target_kind,target_id,account_id,reason,detail,retain_until)
         VALUES($1,$2,$3,$4,$5,$6,$7,now()+make_interval(days=>$8)) RETURNING id",
    )
    .bind(op.name())
    .bind(e.action)
    .bind(e.target_kind)
    .bind(e.target_id)
    .bind(e.account_id)
    .bind(e.reason)
    .bind(e.detail)
    .bind(RETAIN_DAYS as i32)
    .fetch_one(c)
    .await?)
}

async fn log(s: &AppState, op: &Operator, e: Entry<'_>) -> anyhow::Result<i64> {
    let mut c = s.pool.acquire().await?;
    record(&mut c, op, e).await
}

/// Audit rows past their retention whose account is neither suspended nor held. Runs in the
/// maintenance transaction (privacy retention).
pub async fn expire(c: &mut PgConnection) -> crate::error::Result<u64> {
    Ok(sqlx::query(&format!(
        "DELETE FROM moderator_audit m WHERE m.retain_until < now()
           AND (m.account_id IS NULL OR (
             m.account_id NOT IN ({held})
             AND NOT EXISTS (SELECT 1 FROM account_restrictions r WHERE r.account_id=m.account_id AND (r.review_required OR r.suspended_until > now()))))",
        held = crate::legal::HELD
    ))
    .execute(c)
    .await?
    .rows_affected())
}

/// The audit rows, newest first (`legal audit`), optionally for one account.
pub async fn list(s: &AppState, account: Option<&str>, limit: i64) -> anyhow::Result<Vec<Value>> {
    Ok(sqlx::query_scalar(
        "SELECT json_build_object('id',id,'at',at,'operator',operator,'action',action,'target_kind',target_kind,'target_id',target_id,'account',account_id,'reason',reason,'detail',detail)
           FROM moderator_audit WHERE $1::text IS NULL OR account_id=$1 ORDER BY id DESC LIMIT $2",
    )
    .bind(account)
    .bind(limit)
    .fetch_all(&s.pool)
    .await?)
}

// ---- audited moderation actions (`socialhub-server moderation …`) -------------------------

/// The account and kind behind a decision id: an open appeal, a report, or a post.
async fn decision_target(s: &AppState, id: &str) -> anyhow::Result<(&'static str, Option<String>)> {
    let appeal: Option<String> =
        sqlx::query_scalar("SELECT account_id FROM appeals WHERE id=$1 AND status='open'")
            .bind(id)
            .fetch_optional(&s.pool)
            .await?;
    if let Some(account) = appeal {
        return Ok(("appeal", Some(account)));
    }
    let report: Option<Option<String>> = sqlx::query_scalar(
        "SELECT coalesce(r.subject_id,(SELECT p.author_id FROM posts p WHERE r.target_kind='post' AND p.id=r.target_id)) FROM reports r WHERE r.id=$1",
    )
    .bind(id)
    .fetch_optional(&s.pool)
    .await?;
    if let Some(account) = report {
        return Ok(("report", account));
    }
    // A removal request from anyone (DSA Art. 16, notices.rs): no account behind it.
    let notice: Option<String> =
        sqlx::query_scalar("SELECT id FROM removal_notices WHERE id=$1 AND status='open'")
            .bind(id)
            .fetch_optional(&s.pool)
            .await?;
    if notice.is_some() {
        return Ok(("notice", None));
    }
    let author: Option<String> = sqlx::query_scalar("SELECT author_id FROM posts WHERE id=$1")
        .bind(id)
        .fetch_optional(&s.pool)
        .await?;
    Ok(("post", author))
}

/// `moderation queue`: shows report evidence, so the read is logged first.
pub async fn queue(s: &AppState, op: &Operator) -> anyhow::Result<Vec<Value>> {
    let items = crate::reports::queue(s).await?;
    let reports = items.iter().filter(|i| i["kind"] == "report").count();
    log(
        s,
        op,
        Entry {
            action: "read_queue",
            target_kind: "queue",
            target_id: "",
            account_id: None,
            reason: "",
            detail: json!({"items":items.len(),"reports_with_evidence":reports}),
        },
    )
    .await?;
    Ok(items)
}

/// `moderation decide`: a person's decision on a post, report or appeal, with a reason. For a
/// removal the reason is also the statement of reasons the author sees.
pub async fn decide(
    s: &AppState,
    op: &Operator,
    id: &str,
    action: &str,
    why: &str,
) -> anyhow::Result<Value> {
    let why = reason(why)?;
    let (kind, account) = decision_target(s, id).await?;
    let changed = crate::reports::decide(s, id, action, why).await?;
    log(
        s,
        op,
        Entry {
            action: "decide",
            target_kind: kind,
            target_id: id,
            account_id: account.as_deref(),
            reason: why,
            detail: json!({"decision":action,"changed":changed}),
        },
    )
    .await?;
    Ok(changed)
}

/// `moderation suspended`.
pub async fn restricted(s: &AppState, op: &Operator) -> anyhow::Result<Vec<Value>> {
    let items = crate::strikes::restricted(s).await?;
    log(
        s,
        op,
        Entry {
            action: "read_suspended",
            target_kind: "queue",
            target_id: "",
            account_id: None,
            reason: "",
            detail: json!({"items":items.len()}),
        },
    )
    .await?;
    Ok(items)
}

/// `moderation account`: shows an account's rejected posts (their text), so it is logged.
pub async fn account(s: &AppState, op: &Operator, who: &str) -> anyhow::Result<Value> {
    let id = crate::strikes::resolve(s, who).await?;
    log(
        s,
        op,
        Entry {
            action: "read_account",
            target_kind: "account",
            target_id: &id,
            account_id: Some(&id),
            reason: "",
            detail: json!({}),
        },
    )
    .await?;
    crate::strikes::account(s, &id).await
}

/// `moderation rejected-media`: decrypts a rejected post's media. Logged (with the reason)
/// before anything is written.
pub async fn rejected_media(
    s: &AppState,
    op: &Operator,
    rejected_id: &str,
    dir: &str,
    why: &str,
) -> anyhow::Result<Vec<String>> {
    let why = reason(why)?;
    let account: Option<String> =
        sqlx::query_scalar("SELECT account_id FROM rejected_posts WHERE id=$1")
            .bind(rejected_id)
            .fetch_optional(&s.pool)
            .await?;
    let account = account.ok_or_else(|| anyhow::anyhow!("no rejected post {rejected_id}"))?;
    log(
        s,
        op,
        Entry {
            action: "read_rejected_media",
            target_kind: "rejected_post",
            target_id: rejected_id,
            account_id: Some(&account),
            reason: why,
            detail: json!({}),
        },
    )
    .await?;
    crate::strikes::export_media(s, rejected_id, dir).await
}

/// `moderation strike-remove`.
pub async fn strike_remove(
    s: &AppState,
    op: &Operator,
    strike: &str,
    why: &str,
) -> anyhow::Result<Value> {
    let why = reason(why)?;
    let account: Option<String> = sqlx::query_scalar("SELECT account_id FROM strikes WHERE id=$1")
        .bind(strike)
        .fetch_optional(&s.pool)
        .await?;
    let standing = crate::strikes::remove_strike(s, strike, why).await?;
    log(
        s,
        op,
        Entry {
            action: "strike_remove",
            target_kind: "strike",
            target_id: strike,
            account_id: account.as_deref(),
            reason: why,
            detail: json!({"active_strikes":standing["active_strikes"]}),
        },
    )
    .await?;
    Ok(standing)
}

/// `moderation reevaluate-attempt-strikes` (a dry run changes nothing and is not logged).
pub async fn reevaluate(
    s: &AppState,
    op: &Operator,
    dry_run: bool,
    why: &str,
) -> anyhow::Result<Vec<Value>> {
    if dry_run {
        return crate::strikes::reevaluate_attempt_strikes(s, true).await;
    }
    let why = reason(why)?;
    let changes = crate::strikes::reevaluate_attempt_strikes(s, false).await?;
    let revoked = changes.iter().filter(|c| c["action"] == "revoke").count();
    log(
        s,
        op,
        Entry {
            action: "reevaluate_strikes",
            target_kind: "strike",
            target_id: "",
            account_id: None,
            reason: why,
            detail: json!({"looked_at":changes.len(),"revoked":revoked}),
        },
    )
    .await?;
    Ok(changes)
}

/// `moderation lift`.
pub async fn lift(s: &AppState, op: &Operator, who: &str, why: &str) -> anyhow::Result<Value> {
    let why = reason(why)?;
    let id = crate::strikes::resolve(s, who).await?;
    let standing = crate::strikes::lift(s, &id, why).await?;
    log(
        s,
        op,
        Entry {
            action: "lift",
            target_kind: "account",
            target_id: &id,
            account_id: Some(&id),
            reason: why,
            detail: json!({}),
        },
    )
    .await?;
    Ok(standing)
}

/// `moderation extend`.
pub async fn extend(
    s: &AppState,
    op: &Operator,
    who: &str,
    days: i64,
    why: &str,
) -> anyhow::Result<Value> {
    let why = reason(why)?;
    let id = crate::strikes::resolve(s, who).await?;
    let standing = crate::strikes::extend(s, &id, days, why).await?;
    log(
        s,
        op,
        Entry {
            action: "extend",
            target_kind: "account",
            target_id: &id,
            account_id: Some(&id),
            reason: why,
            detail: json!({"days":days,"suspended_until":standing["suspended_until"]}),
        },
    )
    .await?;
    Ok(standing)
}

/// `moderation csam-reports` (metadata only).
pub async fn csam_reports(s: &AppState, op: &Operator) -> anyhow::Result<Vec<Value>> {
    let items = crate::csam::reports(s).await?;
    log(
        s,
        op,
        Entry {
            action: "read_csam_reports",
            target_kind: "csam_report",
            target_id: "",
            account_id: None,
            reason: "",
            detail: json!({"items":items.len()}),
        },
    )
    .await?;
    Ok(items)
}

/// `moderation csam-reported`: the authority's reference is the reason.
pub async fn csam_reported(
    s: &AppState,
    op: &Operator,
    id: &str,
    reference: &str,
) -> anyhow::Result<Value> {
    let reference = reason(reference)?;
    let account: Option<String> =
        sqlx::query_scalar("SELECT account_id FROM csam_reports WHERE id=$1")
            .bind(id)
            .fetch_optional(&s.pool)
            .await?;
    let done = crate::csam::mark_reported(s, id, reference).await?;
    log(
        s,
        op,
        Entry {
            action: "csam_reported",
            target_kind: "csam_report",
            target_id: id,
            account_id: account.as_deref(),
            reason: reference,
            detail: json!({"authority_reference":reference}),
        },
    )
    .await?;
    Ok(done)
}
