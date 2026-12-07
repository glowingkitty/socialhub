//! Legal operations (owner decision 7 Dec 2026): legal holds, data requests, removal orders and
//! the yearly transparency counts. Runbooks: docs/legal/data-requests.md,
//! docs/legal/tco-runbook.md and docs/legal/authorities.md. Every action here is written to
//! the moderator audit log (audit.rs).
//!
//! A legal hold is set only on a valid order for a named account. While it is active, the
//! retention jobs keep that account's existing server data instead of deleting it, and an
//! account deletion keeps a copy of the rows it removes (the same rows as the person's own
//! export) and the account's storage objects until the hold ends. Nothing new is collected:
//! the server never starts reading or logging anything for a held account.
use crate::audit::{self, Entry, Operator};
use crate::state::AppState;
use serde_json::{json, Value};
use sqlx::PgConnection;

/// The accounts under an active legal hold (a subquery for retention jobs).
pub const HELD: &str = "SELECT account_id FROM legal_holds WHERE expires_at > now()";
/// The longest hold one order can set; a renewed order extends it.
pub const MAX_HOLD_DAYS: i64 = 365;
/// How long content removed on a TCO removal order is preserved (Regulation 2021/784 Art. 6).
pub const TCO_PRESERVATION_DAYS: i64 = 183;

/// Whether an account is under an active legal hold.
pub async fn held(c: &mut PgConnection, account: &str) -> crate::error::Result<bool> {
    Ok(sqlx::query_scalar(
        "SELECT EXISTS(SELECT 1 FROM legal_holds WHERE account_id=$1 AND expires_at > now())",
    )
    .bind(account)
    .fetch_one(c)
    .await?)
}

/// Whether a post's author is under an active legal hold (deleting it then only hides it until
/// the hold ends, like a post with an open report).
pub async fn post_author_held(c: &mut PgConnection, post: &str) -> crate::error::Result<bool> {
    Ok(sqlx::query_scalar(&format!(
        "SELECT EXISTS(SELECT 1 FROM posts WHERE id=$1 AND author_id IN ({HELD}))"
    ))
    .bind(post)
    .fetch_one(c)
    .await?)
}

/// Retention of hold data: preserved rows and objects of holds that ended go, then the ended
/// holds themselves (their audit rows stay). Runs in the maintenance transaction.
pub async fn expire(c: &mut PgConnection) -> crate::error::Result<Value> {
    let rows = sqlx::query(&format!(
        "DELETE FROM legal_hold_preserved WHERE account_id NOT IN ({HELD})"
    ))
    .execute(&mut *c)
    .await?
    .rows_affected();
    // The objects go back to the normal deletion queue.
    let objects = sqlx::query(&format!(
        "WITH gone AS (DELETE FROM legal_hold_objects WHERE account_id NOT IN ({HELD}) RETURNING key)
         INSERT INTO object_deletions(key) SELECT key FROM gone ON CONFLICT DO NOTHING"
    ))
    .execute(&mut *c)
    .await?
    .rows_affected();
    let holds = sqlx::query("DELETE FROM legal_holds WHERE expires_at <= now()")
        .execute(&mut *c)
        .await?
        .rows_affected();
    Ok(json!({"preserved_rows":rows,"objects_released":objects,"holds_ended":holds}))
}

/// Called by account erasure inside its transaction, before anything is deleted: for a held
/// account, keep the export rows and mark the storage objects queued for deletion as held.
pub async fn preserve_before_erase(
    c: &mut PgConnection,
    account: &crate::state::Account,
) -> crate::error::Result<bool> {
    if !held(c, &account.id).await? {
        return Ok(false);
    }
    let rows = crate::privacy::export_document(c, account).await?;
    sqlx::query("INSERT INTO legal_hold_preserved(account_id,rows) VALUES($1,$2)")
        .bind(&account.id)
        .bind(rows)
        .execute(&mut *c)
        .await?;
    Ok(true)
}

/// After erasure queued its storage objects (same transaction): the ones queued by this
/// transaction stay until the hold ends.
pub async fn hold_queued_objects(c: &mut PgConnection, account: &str) -> crate::error::Result<()> {
    sqlx::query(
        "INSERT INTO legal_hold_objects(key,account_id) SELECT key,$1 FROM object_deletions WHERE created_at=now() ON CONFLICT DO NOTHING",
    )
    .bind(account)
    .execute(&mut *c)
    .await?;
    Ok(())
}

/// `legal hold-set`: an order names the account; the hold lasts `days` (at most a year; a
/// renewed order sets it again). Recorded in the audit log with the order reference.
pub async fn hold_set(
    s: &AppState,
    op: &Operator,
    who: &str,
    order_reference: &str,
    days: i64,
) -> anyhow::Result<Value> {
    let reference = audit::reason(order_reference)?;
    anyhow::ensure!(
        (1..=MAX_HOLD_DAYS).contains(&days),
        "--days must be between 1 and {MAX_HOLD_DAYS}"
    );
    let id = crate::strikes::resolve(s, who).await?;
    let mut tx = s.pool.begin().await?;
    let until: chrono::DateTime<chrono::Utc> = sqlx::query_scalar(
        "INSERT INTO legal_holds(account_id,order_reference,set_by,expires_at) VALUES($1,$2,$3,now()+make_interval(days=>$4))
         ON CONFLICT(account_id) DO UPDATE SET order_reference=excluded.order_reference,set_by=excluded.set_by,expires_at=excluded.expires_at
         RETURNING expires_at",
    )
    .bind(&id)
    .bind(reference)
    .bind(op.name())
    .bind(days as i32)
    .fetch_one(&mut *tx)
    .await?;
    audit::record(
        &mut tx,
        op,
        Entry {
            action: "legal_hold_set",
            target_kind: "account",
            target_id: &id,
            account_id: Some(&id),
            reason: reference,
            detail: json!({"order_reference":reference,"expires_at":until.to_rfc3339()}),
        },
    )
    .await?;
    tx.commit().await?;
    Ok(json!({"account":id,"held_until":until.to_rfc3339(),"order_reference":reference}))
}

/// `legal hold-clear`: the order ended or was withdrawn. Kept data then follows the normal
/// retention again (preserved copies of a deleted account go at the next maintenance run).
pub async fn hold_clear(
    s: &AppState,
    op: &Operator,
    who: &str,
    why: &str,
) -> anyhow::Result<Value> {
    let why = audit::reason(why)?;
    // The account may be deleted already: accept a held id as is.
    let id = match crate::strikes::resolve(s, who).await {
        Ok(id) => id,
        Err(_) => who.to_owned(),
    };
    let mut tx = s.pool.begin().await?;
    let n = sqlx::query("DELETE FROM legal_holds WHERE account_id=$1")
        .bind(&id)
        .execute(&mut *tx)
        .await?
        .rows_affected();
    anyhow::ensure!(n == 1, "no legal hold on {who}");
    audit::record(
        &mut tx,
        op,
        Entry {
            action: "legal_hold_clear",
            target_kind: "account",
            target_id: &id,
            account_id: Some(&id),
            reason: why,
            detail: json!({}),
        },
    )
    .await?;
    tx.commit().await?;
    Ok(json!({"account":id,"held":false}))
}

/// `legal holds`: active holds (account, order reference, who set it, until when).
pub async fn holds(s: &AppState, op: &Operator) -> anyhow::Result<Vec<Value>> {
    let items: Vec<Value> = sqlx::query_scalar(
        "SELECT json_build_object('account',account_id,'order_reference',order_reference,'set_by',set_by,'created_at',created_at,'expires_at',expires_at,'preserved_copies',(SELECT count(*) FROM legal_hold_preserved p WHERE p.account_id=h.account_id)) FROM legal_holds h WHERE expires_at > now() ORDER BY created_at",
    )
    .fetch_all(&s.pool)
    .await?;
    let mut c = s.pool.acquire().await?;
    audit::record(
        &mut c,
        op,
        Entry {
            action: "read_legal_holds",
            target_kind: "order",
            target_id: "",
            account_id: None,
            reason: "",
            detail: json!({"items":items.len()}),
        },
    )
    .await?;
    Ok(items)
}

/// Outcome of a data request (docs/legal/data-requests.md).
pub const DATA_REQUEST_OUTCOMES: [&str; 3] = ["handed_over", "nothing_held", "refused"];

/// `legal data-request`: record a request from an authority and its outcome. With `export`,
/// writes what the server holds for the account (the same rows as the person's own export, or
/// the preserved copy of a deleted held account) to that file for handing over. Only after a
/// valid court order; see docs/legal/data-requests.md.
pub async fn data_request(
    s: &AppState,
    op: &Operator,
    reference: &str,
    who: &str,
    outcome: &str,
    export: Option<&str>,
) -> anyhow::Result<Value> {
    let reference = audit::reason(reference)?;
    anyhow::ensure!(
        DATA_REQUEST_OUTCOMES.contains(&outcome),
        "--outcome must be one of {}",
        DATA_REQUEST_OUTCOMES.join(", ")
    );
    anyhow::ensure!(
        export.is_none() || outcome == "handed_over",
        "--export only with --outcome handed_over"
    );
    let account: Option<crate::state::Account> =
        sqlx::query_as("SELECT * FROM accounts WHERE id=$1 OR lower(username)=lower($1)")
            .bind(who.trim_start_matches('@'))
            .fetch_optional(&s.pool)
            .await?;
    let id = account.as_ref().map_or(who.to_owned(), |a| a.id.clone());
    let mut tx = s.pool.begin().await?;
    let mut sections = vec![];
    if let Some(path) = export {
        let document = match &account {
            Some(a) => crate::privacy::export_document(&mut tx, a).await?,
            None => sqlx::query_scalar::<_, Value>(
                "SELECT rows FROM legal_hold_preserved WHERE account_id=$1 ORDER BY id DESC LIMIT 1",
            )
            .bind(&id)
            .fetch_optional(&mut *tx)
            .await?
            .ok_or_else(|| anyhow::anyhow!("the server holds nothing for {who}"))?,
        };
        sections = document
            .as_object()
            .map(|o| o.keys().cloned().collect())
            .unwrap_or_default();
        std::fs::write(path, serde_json::to_vec_pretty(&document)?)?;
    }
    audit::record(
        &mut tx,
        op,
        Entry {
            action: "data_request",
            target_kind: "account",
            target_id: &id,
            account_id: Some(&id),
            reason: reference,
            detail: json!({"order_reference":reference,"outcome":outcome,"sections":sections}),
        },
    )
    .await?;
    tx.commit().await?;
    Ok(json!({"account":id,"outcome":outcome,"exported":export,"sections":sections}))
}

/// What the author sees on a post removed after a removal order.
pub const REMOVAL_ORDER_STATEMENT: &str = "Removed after a removal order from a public authority under EU Regulation 2021/784 (terrorist content online). You can ask us for a copy of the order and challenge it before a court of the country that issued it.";
/// The same without naming the order, while the authority asks us not to tell the person yet
/// (Art. 11(3): for up to six weeks, renewable).
pub const CONFIDENTIAL_STATEMENT: &str =
    "A reviewer removed it for breaking the law or our community guidelines.";

/// `legal removal-order`: a TCO removal order (one hour). Removes the named posts at once and,
/// with `account`, suspends the account until a person reviews it and removes all its public
/// posts. Recorded in the audit log with the order reference and issuer.
pub async fn removal_order(
    s: &AppState,
    op: &Operator,
    reference: &str,
    issuer: &str,
    posts: &[String],
    account: Option<&str>,
    confidential: bool,
) -> anyhow::Result<Value> {
    let reference = audit::reason(reference)?;
    let issuer = audit::reason(issuer)?;
    anyhow::ensure!(
        !posts.is_empty() || account.is_some(),
        "name the content: --post ID (repeatable) and/or --account ID"
    );
    let statement = if confidential {
        CONFIDENTIAL_STATEMENT
    } else {
        REMOVAL_ORDER_STATEMENT
    };
    let mut ids: Vec<String> = posts.to_vec();
    let mut suspended = None;
    if let Some(who) = account {
        let id = crate::strikes::resolve(s, who).await?;
        let public: Vec<String> = sqlx::query_scalar(
            "SELECT id FROM posts WHERE author_id=$1 AND visibility='public' AND status NOT IN ('removed','deleted')",
        )
        .bind(&id)
        .fetch_all(&s.pool)
        .await?;
        ids.extend(public);
        sqlx::query("INSERT INTO account_restrictions(account_id,suspended_until,note,updated_at,review_required)VALUES($1,now()+interval '3650 days',$2,now(),true) ON CONFLICT(account_id) DO UPDATE SET suspended_until=greatest(account_restrictions.suspended_until,excluded.suspended_until),note=excluded.note,updated_at=now(),review_required=true,reviewed_at=NULL")
            .bind(&id)
            .bind(format!("removal order {reference}"))
            .execute(&s.pool)
            .await?;
        suspended = Some(id);
    }
    ids.sort();
    ids.dedup();
    let mut removed = vec![];
    for post in &ids {
        let author: Option<String> = sqlx::query_scalar("SELECT author_id FROM posts WHERE id=$1")
            .bind(post)
            .fetch_optional(&s.pool)
            .await?;
        anyhow::ensure!(author.is_some(), "no post {post}");
        crate::reports::decide(s, post, "remove", statement).await?;
        removed.push(json!({"post":post,"account":author}));
    }
    // TCO Art. 6: removed content and related data are preserved for six months (also if the
    // author deletes the post or the account): a hold on each author, never shorter than one
    // already set.
    let mut authors: Vec<&str> = removed
        .iter()
        .filter_map(|r| r["account"].as_str())
        .collect();
    authors.sort();
    authors.dedup();
    for author in &authors {
        sqlx::query(
            "INSERT INTO legal_holds(account_id,order_reference,set_by,expires_at) VALUES($1,$2,$3,now()+make_interval(days=>$4))
             ON CONFLICT(account_id) DO UPDATE SET expires_at=greatest(legal_holds.expires_at,excluded.expires_at)",
        )
        .bind(author)
        .bind(format!("TCO Art. 6 preservation: {reference}"))
        .bind(op.name())
        .bind(TCO_PRESERVATION_DAYS as i32)
        .execute(&s.pool)
        .await?;
    }
    let mut c = s.pool.acquire().await?;
    audit::record(
        &mut c,
        op,
        Entry {
            action: "removal_order",
            target_kind: "order",
            target_id: reference,
            account_id: suspended.as_deref().or_else(|| {
                removed
                    .first()
                    .and_then(|r| r["account"].as_str())
            }),
            reason: issuer,
            detail: json!({"order_reference":reference,"issuer":issuer,"posts":ids,"account_suspended":suspended,"confidential":confidential,"preserved_accounts":authors}),
        },
    )
    .await?;
    Ok(
        json!({"order_reference":reference,"removed_posts":ids,"account_suspended":suspended,"statement":statement}),
    )
}

/// Metrics printed by `legal transparency`, in order, with plain labels.
pub const METRICS: &[(&str, &str)] = &[
    ("reports", "Reports received"),
    ("reports.post", "Reports about posts"),
    ("reports.profile", "Reports about profiles"),
    ("reports.chat", "Reports about chat messages"),
    ("reports.message_request", "Reports about message requests"),
    (
        "report_decisions.automated",
        "Reports decided automatically",
    ),
    ("report_decisions.person", "Reports decided by a person"),
    ("report_outcomes.actioned", "Reports that led to action"),
    ("report_outcomes.dismissed", "Reports dismissed"),
    (
        "removal_requests",
        "Removal requests from anyone (notice form)",
    ),
    ("removal_requests.actioned", "Removal requests acted on"),
    ("removal_requests.dismissed", "Removal requests dismissed"),
    (
        "decide",
        "Decisions by a person (posts, reports, requests and appeals)",
    ),
    (
        "rejected_before_publishing",
        "Posts rejected before publishing",
    ),
    (
        "notices",
        "Notices to authors about hidden posts or comments",
    ),
    ("strikes", "Strikes given"),
    (
        "strikes_removed",
        "Strikes removed (appeal or false positive)",
    ),
    ("suspensions", "Suspensions"),
    ("appeals", "Appeals received"),
    ("appeals.upheld", "Appeals upheld"),
    ("appeals.rejected", "Appeals rejected"),
    ("csam_records", "Known-CSAM matches recorded"),
    (
        "csam_reported",
        "Known-CSAM matches reported to the authority",
    ),
    ("data_request", "Data requests from authorities"),
    ("removal_order", "Removal orders from authorities"),
    ("legal_hold_set", "Legal holds set on an order"),
];

/// `legal transparency --year`: counts only, no personal data (for the yearly report,
/// docs/legal/transparency-report.md). Other metrics found for the year follow the known ones.
pub async fn transparency(s: &AppState, year: i32) -> anyhow::Result<Value> {
    let rows: Vec<(String, i64)> =
        sqlx::query_as("SELECT metric,n FROM transparency_counts WHERE year=$1 ORDER BY metric")
            .bind(year)
            .fetch_all(&s.pool)
            .await?;
    let mut counts = serde_json::Map::new();
    for (metric, _) in METRICS {
        let n = rows
            .iter()
            .find(|(m, _)| m == metric)
            .map_or(0, |(_, n)| *n);
        counts.insert((*metric).into(), json!(n));
    }
    for (metric, n) in &rows {
        if !counts.contains_key(metric) {
            counts.insert(metric.clone(), json!(n));
        }
    }
    Ok(json!({"year":year,"counts":counts}))
}

/// The counts as plain text lines for the report template.
pub fn transparency_text(report: &Value) -> String {
    let mut out = format!("SocialHub transparency counts {}\n", report["year"]);
    let counts = report["counts"].as_object().cloned().unwrap_or_default();
    for (metric, label) in METRICS {
        out.push_str(&format!("{label}: {}\n", counts[*metric]));
    }
    for (metric, n) in &counts {
        if !METRICS.iter().any(|(m, _)| m == metric) {
            out.push_str(&format!("{metric}: {n}\n"));
        }
    }
    out
}
