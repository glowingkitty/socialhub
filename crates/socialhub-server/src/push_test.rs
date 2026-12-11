//! "Send test notification" (docs/specs/push-notifications.md): one push to every Apple device
//! and browser registered for the signed-in account, and each one's answer, so the account
//! can check push delivery on any device by itself.
//!
//! `POST /push/test {"apns_token"?, "endpoint"?}` marks the calling device in the answer:
//! `{"apns_configured", "devices": [{"channel":"apns"|"web","platform","environment",
//! "this_device","ok","status","reason","removed","failures","last_success_at"}]}`.
use crate::{
    api::ApiJson,
    apns::{self, Table},
    error::Result,
    limits::{self, Subject, Window},
    security::current_device,
    state::AppState,
};
use axum::{extract::State, http::HeaderMap, routing::post, Json, Router};
use chrono::{DateTime, Utc};
use serde::Deserialize;
use serde_json::{json, Value};
use sqlx::Row;

pub fn router() -> Router<AppState> {
    Router::new().route("/push/test", post(test))
}

/// At most 5 tests a minute and 30 a day per account.
const TEST_WINDOW: Window = Window::new(Some(5), None, Some(30));

/// The test push's message key (the same text on Apple and web), in the account's language.
pub const TEXT: &str = "server.pushTest";

#[derive(Deserialize, Default)]
#[serde(deny_unknown_fields)]
struct Test {
    apns_token: Option<String>,
    endpoint: Option<String>,
}

async fn test(
    State(s): State<AppState>,
    h: HeaderMap,
    ApiJson(d): ApiJson<Test>,
) -> Result<Json<Value>> {
    let a = current_device(&s, &h).await?;
    limits::check(
        &s,
        &[Subject {
            scope: "push-test",
            who: &a.id,
            window: &TEST_WINDOW,
        }],
        "push_test_limited",
    )
    .await?;
    let mine = d.apns_token.map(|t| t.to_ascii_lowercase());
    let mut devices = vec![];
    let text = crate::i18n::t(crate::i18n::of(&a), TEXT, &[]);
    let outcomes = apns::alert_pushes(&s, &a.id, &text, "test", &Value::Null)
        .await
        .unwrap_or_else(|e| {
            eprintln!("push: test apns failed: {e:#}");
            vec![]
        });
    for (device, outcome) in outcomes {
        let health = health(&s, Table::Alert, &device.token).await;
        let mut entry = json!({
            "channel": "apns",
            "platform": device.platform,
            "environment": device.environment,
            "this_device": mine.as_deref() == Some(device.token.as_str()),
        });
        merge(&mut entry, outcome.json());
        merge(&mut entry, health);
        devices.push(entry);
    }
    let subs = sqlx::query(
        "SELECT id, endpoint, p256dh, auth FROM push_subscriptions WHERE account_id=$1 ORDER BY created_at DESC",
    )
    .bind(&a.id)
    .fetch_all(&s.pool)
    .await?;
    if !subs.is_empty() {
        let vapid = crate::reminders::vapid(&s).await?;
        let client = crate::http::builder()
            .timeout(std::time::Duration::from_secs(10))
            .build()
            .map_err(|e| crate::error::ApiError::new(500, e.to_string()))?;
        for sub in subs {
            let (id, endpoint, p256dh, auth): (String, String, String, String) = (
                sub.get("id"),
                sub.get("endpoint"),
                sub.get("p256dh"),
                sub.get("auth"),
            );
            let result = crate::reminders::send_with(
                &s,
                &client,
                &vapid,
                (&endpoint, &p256dh, &auth),
                &json!({"v": 1, "test": true}),
                s.now(),
                600,
                "high",
            )
            .await;
            let (ok, removed, reason) = match &result {
                Ok(true) => (true, false, None),
                Ok(false) => (false, true, Some("subscription_gone".to_owned())),
                Err(e) => (false, false, Some(format!("{e:#}"))),
            };
            if removed {
                sqlx::query("DELETE FROM push_subscriptions WHERE id=$1")
                    .bind(&id)
                    .execute(&s.pool)
                    .await?;
            }
            let mut entry = json!({
                "channel": "web",
                "platform": "web",
                "environment": null,
                "this_device": d.endpoint.as_deref() == Some(endpoint.as_str()),
                "ok": ok,
                "status": null,
                "reason": reason,
                "removed": removed,
            });
            if !removed {
                merge(&mut entry, web_health(&s, &endpoint).await);
            }
            devices.push(entry);
        }
    }
    eprintln!(
        "push: test account={} devices={} delivered={}",
        &a.id[..a.id.len().min(8)],
        devices.len(),
        devices.iter().filter(|d| d["ok"] == true).count()
    );
    Ok(Json(json!({
        "apns_configured": apns::configured(&s),
        "devices": devices,
    })))
}

/// `server push-test <account>`: the same test push to the account's Apple devices, for an
/// operator check (no browsers: those need nothing from the APNs setup). Logs like every send.
pub async fn operator(s: &AppState, account: &str) -> Result<Value> {
    let text = crate::i18n::t(crate::i18n::account_language(s, account).await, TEXT, &[]);
    let outcomes = apns::alert_pushes(s, account, &text, "test", &Value::Null)
        .await
        .map_err(|e| crate::error::ApiError::new(500, format!("{e:#}")))?;
    let devices: Vec<Value> = outcomes
        .into_iter()
        .map(|(device, outcome)| {
            let mut entry = json!({
                "device": apns::short(&device.token),
                "platform": device.platform,
                "environment": device.environment,
            });
            merge(&mut entry, outcome.json());
            entry
        })
        .collect();
    Ok(json!({"apns_configured": apns::configured(s), "devices": devices}))
}

fn merge(into: &mut Value, from: Value) {
    if let (Some(into), Some(from)) = (into.as_object_mut(), from.as_object()) {
        for (k, v) in from {
            into.insert(k.clone(), v.clone());
        }
    }
}

type HealthRow = (i32, Option<DateTime<Utc>>);
async fn health(s: &AppState, table: Table, token: &str) -> Value {
    let table = match table {
        Table::Alert => "alert_tokens",
        Table::Voip => "voip_tokens",
    };
    let row: Option<HealthRow> = sqlx::query_as(&format!(
        "SELECT failures, last_success_at FROM {table} WHERE token=$1"
    ))
    .bind(token)
    .fetch_optional(&s.pool)
    .await
    .ok()
    .flatten();
    health_json(row)
}
async fn web_health(s: &AppState, endpoint: &str) -> Value {
    let row: Option<HealthRow> = sqlx::query_as(
        "SELECT failures, last_success_at FROM push_subscriptions WHERE endpoint=$1 LIMIT 1",
    )
    .bind(endpoint)
    .fetch_optional(&s.pool)
    .await
    .ok()
    .flatten();
    health_json(row)
}
fn health_json(row: Option<HealthRow>) -> Value {
    match row {
        Some((failures, last)) => {
            json!({"failures": failures, "last_success_at": last.map(|t| t.to_rfc3339())})
        }
        None => json!({"failures": 0, "last_success_at": null}),
    }
}
