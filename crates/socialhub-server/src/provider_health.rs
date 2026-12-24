//! Health of the external check providers (docs/specs/profile-images.md "Provider outages").
//!
//! Public posts pass Jev (guidelines), Sightengine (nudity, AI generation) and the CSAM hash
//! lookups; public profile pictures and backgrounds pass only the CSAM hash lookup (fingerprints
//! computed on this server; no profile picture goes to any outside service, owner 19 Dec 2026).
//! When a provider can't answer, this module makes that visible instead of silent:
//!
//! - each failure is logged on stderr with the provider, the problem and the provider's message;
//! - `provider_status` keeps the last outcome per provider and since when it holds;
//! - the owner (`SOCIALHUB_ADMIN_EMAIL`) gets an email when a provider starts failing, again at
//!   most every [`REALERT_HOURS`] while it keeps failing (or at once when the problem changes),
//!   and one when it works again;
//! - the worker probes each configured provider every [`PROBE_HOURS`] unless real traffic proved
//!   it healthy meanwhile (one cheap call: a plain grey picture with the `genai` model only, a
//!   one-word text for Jev), so an outage is noticed without anyone uploading a picture;
//! - `GET /health/providers` (the admin's session only) and `socialhub-server providers
//!   [--probe]` show the state.
use crate::{ai_detect, error::Result, moderation, state::AppState};
use serde_json::{json, Value};

type Time = chrono::DateTime<chrono::Utc>;
/// The previous problem and alert time of a provider that was failing.
type WasFailing = Option<(Option<String>, Option<Time>)>;
/// One `provider_status` row: provider, ok, problem, detail, since, checked_at.
type StatusRow = (String, bool, Option<String>, Option<String>, Time, Time);

/// Alert again while a provider keeps failing with the same problem.
pub const REALERT_HOURS: i64 = 6;
/// Probe a provider when nothing (traffic or probe) checked it for this long.
pub const PROBE_HOURS: i64 = 6;
/// After a failure, skip the provider for this long (seconds) so uploads don't each wait for
/// it: a used-up plan or refused key, and a timeout, rate limit or server error.
pub const PAUSE_PERSISTENT_SECS: i64 = 600;
pub const PAUSE_TRANSIENT_SECS: i64 = 60;
/// Send the recovery email after this long even if queued items are still waiting.
pub const RECOVERY_MAIL_AFTER_MINUTES: i64 = 60;

/// The problem a provider failed with moments ago, if it is still within its pause: callers
/// then go straight to their fallback instead of waiting for it again. `None` when it worked
/// last, or when the pause ran out (the next call is the test whether it works again).
pub async fn paused(s: &AppState, provider: &str) -> Option<String> {
    let row: Option<(String, f64)> = sqlx::query_as(
        "SELECT problem, extract(epoch FROM now()-checked_at)::float8 FROM provider_status WHERE provider=$1 AND NOT ok AND problem IS NOT NULL",
    )
    .bind(provider)
    .fetch_optional(&s.pool)
    .await
    .ok()
    .flatten();
    let (problem, age) = row?;
    let pause = if persistent(provider, &problem) {
        PAUSE_PERSISTENT_SECS
    } else {
        PAUSE_TRANSIENT_SECS
    };
    (age < pause as f64).then_some(problem)
}

/// Problems of the CSAM lookups and Jev that retrying won't fix.
fn persistent(provider: &str, problem: &str) -> bool {
    match provider {
        "sightengine" => matches!(
            problem,
            "quota_exhausted" | "credentials_rejected" | "not_configured"
        ),
        _ => {
            problem.ends_with("_http_401")
                || problem.ends_with("_http_402")
                || problem.ends_with("_http_403")
                || problem == "no_provider_route"
                || problem == "not_configured"
        }
    }
}

fn what(provider: &str) -> &'static str {
    match provider {
        "sightengine" => "Sightengine (nudity, AI-generated and face checks)",
        "jev" => "Jev (community guideline checks)",
        "csam" => "CSAM hash lookups",
        _ => "a check provider",
    }
}

/// A provider failed: log it, keep it, alert the owner (rate limited). Never fails itself.
pub async fn failed(s: &AppState, provider: &str, problem: &str, detail: &str) {
    let detail: String = detail.chars().take(480).collect();
    eprintln!("provider {provider} failed: {problem}: {detail}");
    let row: std::result::Result<Option<(bool, chrono::DateTime<chrono::Utc>)>, _> =
        sqlx::query_as(
            "INSERT INTO provider_status(provider,ok,problem,detail,since,checked_at)VALUES($1,false,$2,$3,now(),now())
             ON CONFLICT(provider) DO UPDATE SET ok=false,problem=excluded.problem,detail=excluded.detail,
               since=CASE WHEN provider_status.ok THEN now() ELSE provider_status.since END,checked_at=now()
             RETURNING (alerted_at IS NULL OR alerted_at < now()-make_interval(hours=>$4::int) OR alerted_problem IS DISTINCT FROM $2), since",
        )
        .bind(provider)
        .bind(problem)
        .bind(&detail)
        .bind(REALERT_HOURS as i32)
        .fetch_optional(&s.pool)
        .await;
    let Ok(Some((due, since))) = row else {
        eprintln!("provider {provider}: could not record the failure");
        return;
    };
    if !due {
        return;
    }
    // Claim the alert (another server or the worker may race for it).
    let claimed = sqlx::query(
        "UPDATE provider_status SET alerted_at=now(),alerted_problem=$2 WHERE provider=$1 AND (alerted_at IS NULL OR alerted_at < now()-make_interval(hours=>$3::int) OR alerted_problem IS DISTINCT FROM $2)",
    )
    .bind(provider)
    .bind(problem)
    .bind(REALERT_HOURS as i32)
    .execute(&s.pool)
    .await
    .map(|r| r.rows_affected() == 1)
    .unwrap_or(false);
    if !claimed {
        return;
    }
    let (subject, body) = down_text(
        &s.settings.product_name,
        provider,
        problem,
        &detail,
        &since.to_string(),
    );
    alert(
        s,
        &subject,
        &body,
        json!({"kind":"provider_down","provider":provider,"problem":problem}),
    )
    .await;
}

pub(crate) fn down_text(
    product: &str,
    provider: &str,
    problem: &str,
    detail: &str,
    since: &str,
) -> (String, String) {
    let effect = if persistent(provider, problem) {
        "This does not heal by itself: someone has to act (for example top up or upgrade the plan, or replace the key in Vault and redeploy)."
    } else {
        "This may be temporary; you get another email if it is still failing in a few hours."
    };
    let meanwhile = if provider == "csam" {
        "While it fails, public posts and events with pictures stay pending (their authors only see a longer wait; nothing with a picture is published unchecked), new public profile pictures and backgrounds can't be saved (group photos are checked on the device only), and reported pictures are not matched. Posts are retried every few minutes and publish by themselves once matching works again."
    } else if provider == "sightengine" {
        "Users don't notice: posts and uploads keep working. Nudity checks fall back to Jev (synchronously, as before); a post whose pictures Jev can't read either is held and rechecked for nudity once Sightengine answers. AI-generated detection of public posts goes to the recheck queue (profile pictures and backgrounds are never sent to it); the worker checks it again with back-off once Sightengine answers and adds the AI labels then. You get one recovery email with how many queued items were checked. CSAM hash matching does not depend on Sightengine and is never skipped."
    } else {
        "While it fails, public posts wait for their check. Profile pictures, backgrounds and group photos don't depend on it (they never go to an outside service)."
    };
    let name = what(provider);
    (
        format!("URGENT {product}: {name} is failing ({problem})"),
        format!(
            "{name} is failing on {product}.\n\nProblem: {problem}\nProvider says: {detail}\nFailing since: {since}\n\n{meanwhile}\n\n{effect}\n\nState: GET /health/providers, or `socialhub-server providers --probe` on the server.\n"
        ),
    )
}

/// A provider answered: mark it healthy (and tell the owner when it had been failing).
pub async fn worked(s: &AppState, provider: &str) {
    let was: std::result::Result<WasFailing, _> =
        sqlx::query_as(
            "WITH old AS (SELECT provider,problem,alerted_at,since FROM provider_status WHERE provider=$1 AND NOT ok)
             INSERT INTO provider_status(provider,ok,since,checked_at)VALUES($1,true,now(),now())
             ON CONFLICT(provider) DO UPDATE SET ok=true,problem=NULL,detail=NULL,checked_at=now(),
               since=CASE WHEN provider_status.ok THEN provider_status.since ELSE now() END,
               alerted_at=CASE WHEN provider_status.ok THEN provider_status.alerted_at ELSE NULL END,
               alerted_problem=CASE WHEN provider_status.ok THEN provider_status.alerted_problem ELSE NULL END,
               recovery_due_since=CASE WHEN provider_status.ok THEN provider_status.recovery_due_since
                 WHEN $1='sightengine' AND provider_status.alerted_at IS NOT NULL THEN coalesce(provider_status.recovery_due_since, provider_status.since)
                 ELSE provider_status.recovery_due_since END
             RETURNING (SELECT problem FROM old),(SELECT alerted_at FROM old)",
        )
        .bind(provider)
        .fetch_optional(&s.pool)
        .await;
    if let Ok(Some((Some(problem), alerted))) = was {
        eprintln!("provider {provider} works again (was: {problem})");
        // Sightengine's recovery email waits for its recheck queue (ai_recheck::drain), so it
        // can say how many queued items were checked.
        if alerted.is_some() && provider != "sightengine" {
            alert(
                s,
                &format!("{}: {} works again", s.settings.product_name, what(provider)),
                &format!(
                    "{} answers again on {} (it had failed with {problem}). Picture checks work again.\n",
                    what(provider),
                    s.settings.product_name
                ),
                json!({"kind":"provider_recovered","provider":provider}),
            )
            .await;
        }
    }
}

/// The recovery email of a provider whose queue has been worked off (or after
/// [`RECOVERY_MAIL_AFTER_MINUTES`]), once: `counts` says what happened to the queued items.
pub async fn send_recovery(s: &AppState, provider: &str, down_since: Time, counts: &Value) {
    let (subject, body) = recovery_text(
        &s.settings.product_name,
        provider,
        &down_since.to_string(),
        counts,
    );
    alert(
        s,
        &subject,
        &body,
        json!({"kind":"provider_recovered","provider":provider,"counts":counts}),
    )
    .await;
}

pub(crate) fn recovery_text(
    product: &str,
    provider: &str,
    down_since: &str,
    counts: &Value,
) -> (String, String) {
    let name = what(provider);
    (
        format!(
            "{product}: {name} works again ({} queued item(s) checked)",
            counts["done"]
        ),
        format!(
            "{name} answers again on {product} (it had been failing since {down_since}).\n\nQueued while it was down: {} item(s)\nChecked now: {} (labelled AI-generated: {})\nNo longer needed (edited, replaced or deleted meanwhile): {}\nStill waiting: {}\n\nNothing else to do.\n",
            counts["queued"],
            counts["done"],
            counts["ai"],
            counts["stale"],
            counts["pending"],
        ),
    )
}

/// An operator email: stays English (not in the message catalog, docs/i18n.md).
async fn alert(s: &AppState, subject: &str, body: &str, meta: Value) {
    let Some(to) = s.settings.moderation.admin_email.clone() else {
        eprintln!("provider alert (no SOCIALHUB_ADMIN_EMAIL): {subject}");
        return;
    };
    if let Err(e) =
        crate::email::to_admin(s, &to, (subject.to_owned(), body.to_owned()), meta).await
    {
        eprintln!("provider alert email failed: {} ({subject})", e.detail);
    }
}

/// Every provider's last state, without the provider's messages (`GET /health/providers`, admin
/// only; the CLI `providers` passes `details`).
pub async fn status(s: &AppState, details: bool) -> Result<Value> {
    let rows: Vec<StatusRow> = sqlx::query_as(
        "SELECT provider,ok,problem,detail,since,checked_at FROM provider_status ORDER BY provider",
    )
    .fetch_all(&s.pool)
    .await?;
    let mut out = serde_json::Map::new();
    for (provider, ok, problem, detail, since, checked) in rows {
        let mut v = json!({"ok":ok,"problem":problem,"since":since,"checked_at":checked});
        if details {
            v["detail"] = json!(detail);
        }
        out.insert(provider, v);
    }
    let configured = json!({
        "sightengine": s.settings.ai_detection.provider == "sightengine",
        "jev": s.settings.moderation.provider == "jev",
        "csam": !s.settings.csam.hash_providers.is_empty(),
    });
    let ok = out.values().all(|v| v["ok"] == true);
    Ok(json!({"ok":ok,"providers":out,"configured":configured}))
}

/// A plain grey 256 px PNG (generated here; no real content is ever sent by a probe).
fn probe_image() -> moderation::Image {
    let img = image::RgbImage::from_fn(256, 256, |x, y| {
        let v = 110 + ((x / 32 + y / 32) % 2) as u8 * 40;
        image::Rgb([v, v, v])
    });
    let mut bytes = std::io::Cursor::new(vec![]);
    let _ = image::DynamicImage::ImageRgb8(img).write_to(&mut bytes, image::ImageFormat::Png);
    moderation::Image {
        mime: "image/png",
        bytes: bytes.into_inner(),
    }
}

async fn due(s: &AppState, provider: &str, force: bool) -> bool {
    if force {
        return true;
    }
    sqlx::query_scalar::<_, bool>(
        "SELECT checked_at < now()-make_interval(hours=>$2::int) FROM provider_status WHERE provider=$1",
    )
    .bind(provider)
    .bind(PROBE_HOURS as i32)
    .fetch_optional(&s.pool)
    .await
    .ok()
    .flatten()
    .unwrap_or(true)
}

/// Probe the configured providers that nothing checked for [`PROBE_HOURS`] (all with `force`).
pub async fn probe(s: &AppState, force: bool) -> Result<Value> {
    let mut probed = vec![];
    // A production server without CSAM matching tells the admin even before anyone posts.
    if !s.settings.development
        && s.settings.csam.hash_providers.is_empty()
        && due(s, "csam", force).await
    {
        failed(
            s,
            "csam",
            "not_configured",
            "no CSAM hash provider is configured (SOCIALHUB_CSAM hash_providers is empty)",
        )
        .await;
        probed.push("csam");
    }
    let ai = &s.settings.ai_detection;
    if ai.provider == "sightengine" && due(s, "sightengine", force).await {
        match ai_detect::analyze_checked(ai, &probe_image(), "genai").await {
            Ok(_) => worked(s, "sightengine").await,
            Err(f) => failed(s, "sightengine", f.problem(), &f.detail()).await,
        }
        probed.push("sightengine");
    }
    let m = &s.settings.moderation;
    if m.provider == "jev" && due(s, "jev", force).await {
        let input = moderation::Input {
            context: "group_name",
            text: "Hiking friends".into(),
            images: vec![],
        };
        match moderation::check(m, &input).await {
            Ok(_) => worked(s, "jev").await,
            Err(e) => {
                let cause = e
                    .extra
                    .as_ref()
                    .and_then(|x| x.get("cause"))
                    .and_then(Value::as_str)
                    .unwrap_or("moderation_unavailable")
                    .to_owned();
                failed(s, "jev", &cause, &e.detail).await
            }
        }
        probed.push("jev");
    }
    let mut out = status(s, true).await?;
    out["probed"] = json!(probed);
    Ok(out)
}

/// Whether a failure of this provider and problem is one users should be told about as
/// "paused" (it needs the owner) rather than "try again in a few minutes".
pub fn is_persistent(provider: &str, problem: &str) -> bool {
    persistent(provider, problem)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn used_up_plans_and_refused_keys_need_the_owner() {
        assert!(is_persistent("sightengine", "quota_exhausted"));
        assert!(is_persistent("sightengine", "credentials_rejected"));
        assert!(!is_persistent("sightengine", "timeout"));
        assert!(!is_persistent("sightengine", "rate_limited"));
        assert!(is_persistent("jev", "typesafe_http_401"));
        assert!(is_persistent("jev", "no_provider_route"));
        assert!(!is_persistent("jev", "typesafe_timeout"));
        assert!(!is_persistent("jev", "typesafe_http_503"));
    }

    #[test]
    fn the_probe_picture_is_a_real_png() {
        let img = probe_image();
        assert!(image::load_from_memory(&img.bytes).is_ok());
    }
}
