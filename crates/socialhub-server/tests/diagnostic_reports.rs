mod common;
use common::System;
use serde_json::{json, Value};

#[test]
fn report_receipt_survives_retry_and_storage_expires() {
    let system = System::new();
    let client = reqwest::blocking::Client::new();
    let url = format!("{}/diagnostic-reports", system.base);
    let id = uuid::Uuid::new_v4().to_string();
    let report = json!({
        "id": id, "description": "Synthetic call had no audio.",
        "entries": [[1785621000000_u64, 4, 3, 200, 47]],
        "screenshot": null,
    });
    let send = |body: &Value| client.post(&url).json(body).send().unwrap();
    let first = send(&report);
    assert_eq!(first.status().as_u16(), 200);
    assert_eq!(first.json::<Value>().unwrap()["id"], id);
    assert_eq!(send(&report).json::<Value>().unwrap()["id"], id);
    let mut invalid = report.clone();
    invalid["entries"][0][4] = "synthetic-private-file-name".into();
    assert_eq!(send(&invalid).status().as_u16(), 422);
    let mut changed = report;
    changed["description"] = "Different report".into();
    assert_eq!(send(&changed).status().as_u16(), 409);
    system.runtime.block_on(async {
        let saved: Value = sqlx::query_scalar("SELECT payload FROM diagnostic_reports")
            .fetch_one(&system.state.pool)
            .await
            .unwrap();
        assert!(!saved.to_string().contains("Synthetic call"));
        assert!(!saved.to_string().contains("1785621000000"));
        let key = hex::decode(socialhub_server::security::keyed(
            "diagnostic-reports-at-rest-v1",
            "",
        ))
        .unwrap();
        let plain = socialhub_crypto::open_bytes(
            &key,
            &saved,
            &json!({"purpose": "diagnostic-report-v1", "id": id}),
        )
        .unwrap();
        let body: Value = serde_json::from_slice(&plain).unwrap();
        assert_eq!(body["description"], "Synthetic call had no audio.");
        let operator = socialhub_server::audit::Operator::new("diagnostics-test").unwrap();
        socialhub_server::diagnostic_reports::read(
            &system.state, &operator, None, Some("had no audio"), 1, false,
        ).await.unwrap();
        socialhub_server::diagnostic_reports::read(
            &system.state, &operator, Some(&id), None, 1, false,
        ).await.unwrap();
        let audited: i64 = sqlx::query_scalar(
            "SELECT count(*) FROM moderator_audit WHERE action='diagnostic_report_read' AND target_id=$1",
        ).bind(&id).fetch_one(&system.state.pool).await.unwrap();
        assert_eq!(audited, 2);

        sqlx::query("UPDATE diagnostic_reports SET received_at=now()-interval '91 days'")
            .execute(&system.state.pool)
            .await
            .unwrap();
        socialhub_server::diagnostic_reports::maintain(&system.state)
            .await
            .unwrap();
        let count = sqlx::query_scalar::<_, i64>("SELECT count(*) FROM diagnostic_reports")
            .fetch_one(&system.state.pool)
            .await
            .unwrap();
        assert_eq!(count, 0);
    });
}
