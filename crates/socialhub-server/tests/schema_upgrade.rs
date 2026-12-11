//! Adopt an existing Alembic 0001 database without copying or rewriting retained records.
use anyhow::{ensure, Result};
use serde_json::{json, Value};
use socialhub_server::{AppState, Settings};
use sqlx::{postgres::PgPoolOptions, Row};

#[tokio::test]
async fn alembic_0001_data_survives_sqlx_adoption_and_repeated_migration() -> Result<()> {
    let settings = Settings {
        development: true,
        ..Settings::default()
    };
    let admin = PgPoolOptions::new()
        .max_connections(1)
        .connect(&settings.database_url)
        .await?;
    let schema = format!("rust_upgrade_{}", uuid::Uuid::new_v4().simple());
    // This is the original PostgreSQL schema-only dump, including Alembic's version
    // table, constraints, indexes and identity sequences. Never touch public.
    let dump = include_str!("fixtures/legacy-schema.sql")
        .replace("CREATE SCHEMA public;", &format!("CREATE SCHEMA {schema};"))
        .replace(
            "COMMENT ON SCHEMA public ",
            &format!("COMMENT ON SCHEMA {schema} "),
        )
        .replace("public.", &format!("{schema}."))
        .replace(
            "set_config('search_path', '', false)",
            &format!("set_config('search_path', '{schema}', false)"),
        );
    let result = async {
        sqlx::raw_sql(&dump).execute(&admin).await?;
        let mut adopted = settings.clone();
        adopted.database_url =
            format!("{}?options=-csearch_path%3D{schema}", settings.database_url);
        let state = AppState::connect(adopted).await?;
        let result = exercise_upgrade(&state).await;
        state.pool.close().await;
        result
    }
    .await;
    let cleanup = sqlx::query(&format!("DROP SCHEMA IF EXISTS {schema} CASCADE"))
        .execute(&admin)
        .await;
    admin.close().await;
    result?;
    cleanup?;
    Ok(())
}

async fn exercise_upgrade(state: &AppState) -> Result<()> {
    let account = uuid::Uuid::new_v4().to_string();
    let record = uuid::Uuid::new_v4().to_string();
    let post = uuid::Uuid::new_v4().to_string();
    let bundle = json!({"v":1,"encrypted_vault":{"v":1,"nonce":"retained-nonce","ciphertext":"retained-vault"},"prf_wrappers":{"credential":"retained-credential-wrapper"}});
    let envelope =
        json!({"v":1,"nonce":"retained-record-nonce","ciphertext":"retained-record-ciphertext"});
    sqlx::query("INSERT INTO alembic_version(version_num) VALUES('0001')")
        .execute(&state.pool)
        .await?;
    // Before migration there are no SQL server defaults: SQLAlchemy populated these.
    sqlx::query("INSERT INTO accounts(id,email,username,bundle,auth_public_key,signing_public_key,receiving_public_key,revision,share_met_history,met_min_version,close_min_version,plan,profile_status,public_profile,created_at)VALUES($1,'legacy@example.test','legacy_user',$2,'retained-auth-key','retained-signing-key','retained-receiving-key',7,false,4,3,'basic','validated','{}',now())")
        .bind(&account).bind(&bundle).execute(&state.pool).await?;
    sqlx::query("INSERT INTO encrypted_records(owner_id,id,purpose,revision,envelope,updated_at)VALUES($1,$2,'contact',5,$3,now())").bind(&account).bind(&record).bind(&envelope).execute(&state.pool).await?;
    sqlx::query("INSERT INTO posts(id,author_id,parent_id,root_id,epoch_id,visibility,header,signature,notice_signature,payload,wrapped_key,status,request_hash,created_at)VALUES($1,$2,NULL,$1,NULL,'public','{}','retained-signature','retained-notice','{\"text\":\"retained body\"}',NULL,'published','retained-request-hash',now())").bind(&post).bind(&account).execute(&state.pool).await?;
    let before: Value = sqlx::query_scalar("SELECT json_build_object('account',(to_jsonb(a)-'device_origin'-'last_seen_at'-'synthetic'-'discovery_listed'-'message_requests_open'-'pq_identity'-'password_verifier'-'second_factor'-'expires_at'-'language'),'record',(to_jsonb(r)-'seq'-'deleted'-'write_id'-'object_refs'),'post',(to_jsonb(p)-'moderation'-'deleted_at'-'labels'-'kind'-'revision'-'updated_at'-'previous'-'edited_at'-'paid_partnership'-'profile_pinned_at'-'engagement_edit_locked')) FROM accounts a JOIN encrypted_records r ON r.owner_id=a.id JOIN posts p ON p.author_id=a.id WHERE a.id=$1").bind(&account).fetch_one(&state.pool).await?;
    let identity: i64 = sqlx::query_scalar("SELECT sequence FROM posts WHERE id=$1")
        .bind(&post)
        .fetch_one(&state.pool)
        .await?;
    state.migrate().await?;
    let after: Value = sqlx::query_scalar("SELECT json_build_object('account',(to_jsonb(a)-'device_origin'-'last_seen_at'-'synthetic'-'discovery_listed'-'message_requests_open'-'pq_identity'-'password_verifier'-'second_factor'-'expires_at'-'language'),'record',(to_jsonb(r)-'seq'-'deleted'-'write_id'-'object_refs'),'post',(to_jsonb(p)-'moderation'-'deleted_at'-'labels'-'kind'-'revision'-'updated_at'-'previous'-'edited_at'-'paid_partnership'-'profile_pinned_at'-'engagement_edit_locked')) FROM accounts a JOIN encrypted_records r ON r.owner_id=a.id JOIN posts p ON p.author_id=a.id WHERE a.id=$1").bind(&account).fetch_one(&state.pool).await?;
    ensure!(
        before == after,
        "SQLx adoption changed retained account, encrypted record or post"
    );
    // Columns added after Alembic 0001 start empty for retained rows: English (0103), not pinned
    // (0067) and, for a post below the engagement thresholds, still editable (0073).
    let added = sqlx::query("SELECT a.language, p.profile_pinned_at IS NULL AS unpinned, p.engagement_edit_locked FROM accounts a JOIN posts p ON p.author_id=a.id WHERE a.id=$1")
        .bind(&account)
        .fetch_one(&state.pool)
        .await?;
    ensure!(
        added.get::<Option<String>, _>("language").is_none()
            && added.get::<bool, _>("unpinned")
            && !added.get::<bool, _>("engagement_edit_locked"),
        "SQLx adoption gave retained rows non-default values in later columns"
    );
    let alembic: String = sqlx::query_scalar("SELECT version_num FROM alembic_version")
        .fetch_one(&state.pool)
        .await?;
    ensure!(
        alembic == "0001",
        "legacy migration provenance was modified"
    );
    let fresh = uuid::Uuid::new_v4().to_string();
    let defaults = sqlx::query("INSERT INTO accounts(id,email,username,bundle,auth_public_key,signing_public_key,receiving_public_key)VALUES($1,'new@example.test','new_user','{}','new-auth','new-signing','new-receiving')RETURNING revision,share_met_history,met_min_version,close_min_version,plan,profile_status,public_profile,created_at")
        .bind(&fresh).fetch_one(&state.pool).await?;
    ensure!(
        defaults.get::<i32, _>("revision") == 1 && defaults.get::<bool, _>("share_met_history"),
        "account defaults differ from legacy model"
    );
    ensure!(
        defaults.get::<i32, _>("met_min_version") == 1
            && defaults.get::<i32, _>("close_min_version") == 1,
        "audience defaults differ"
    );
    ensure!(
        defaults.get::<String, _>("plan") == "free"
            && defaults.get::<String, _>("profile_status") == "incomplete"
            && defaults.get::<Value, _>("public_profile") == json!({}),
        "profile defaults differ"
    );
    let created: chrono::DateTime<chrono::Utc> = defaults.get("created_at");
    ensure!(created <= chrono::Utc::now(), "created_at default missing");
    let next = uuid::Uuid::new_v4().to_string();
    let next_identity: i64 = sqlx::query_scalar("INSERT INTO posts(id,author_id,root_id,visibility,header,signature,notice_signature,payload,request_hash)VALUES($1,$2,$1,'public','{}','new-signature','new-notice','{}','new-request-hash')RETURNING sequence").bind(&next).bind(&fresh).fetch_one(&state.pool).await?;
    ensure!(
        next_identity > identity,
        "legacy post identity sequence was reset"
    );
    state.migrate().await?;
    let runs: i64 = sqlx::query_scalar("SELECT count(*) FROM _sqlx_migrations WHERE success")
        .fetch_one(&state.pool)
        .await?;
    let migrations = sqlx::migrate!("./migrations").iter().count() as i64;
    ensure!(
        runs == migrations,
        "repeated migration did not remain idempotent"
    );
    let seq: i64 =
        sqlx::query_scalar("SELECT seq FROM encrypted_records WHERE owner_id=$1 AND id=$2")
            .bind(&account)
            .bind(&record)
            .fetch_one(&state.pool)
            .await?;
    ensure!(seq == 1, "existing records must join the sync feed");
    let retained: Value =
        sqlx::query_scalar("SELECT envelope FROM encrypted_records WHERE owner_id=$1 AND id=$2")
            .bind(&account)
            .bind(&record)
            .fetch_one(&state.pool)
            .await?;
    ensure!(
        retained == envelope,
        "second migration changed encrypted data"
    );
    let count: i64 = sqlx::query_scalar("SELECT count(*) FROM accounts")
        .fetch_one(&state.pool)
        .await?;
    ensure!(count == 2, "adoption copied or removed accounts");
    Ok(())
}
