//! Operator-only fixture for the two-device call check on staging (owner, 12 Dec 2026;
//! apple/SocialHubUITests/LiveCallPairUITests.swift, apple/scripts/device-call-pair.sh,
//! docs/specs/test-accounts.md).
//!
//! Two hidden test accounts, `call-device-a@example.org` and `call-device-b@example.org`,
//! connected to each other, plan Plus (calls), password only (no second step) so a cabled iPhone,
//! iPad or the Mac app signs in by UI test. No chat is seeded: the calling device starts it after
//! both devices signed in, so both are members. Erased 21 days after creation; `reset` recreates
//! them. The password comes from `SOCIALHUB_CALL_PAIR_PASSWORD` (the operator's private env file,
//! never in git).
//!
//!   staging_call_pair seed|reset|expires
use anyhow::{ensure, Context, Result};
use rand::Rng;
use socialhub_client_core::{native::NativeTransport, recovery, text, Client};
use socialhub_server::{
    security::{hash, uid},
    AppState, Settings,
};
use std::env;

const API: &str = "https://socialhub-api.glowingkitty.com/api";
const ORIGIN: &str = "https://socialhub.glowingkitty.com";
const A: (&str, &str) = ("call-device-a@example.org", "calldevicea");
const B: (&str, &str) = ("call-device-b@example.org", "calldeviceb");
const LIFETIME_DAYS: i32 = 21;
type Device = Client<NativeTransport>;

fn main() -> Result<()> {
    let settings = Settings::from_env()?;
    ensure!(
        settings.origin.trim_end_matches('/') == ORIGIN && !settings.development,
        "call pair fixtures are restricted to SocialHub staging"
    );
    let password =
        env::var("SOCIALHUB_CALL_PAIR_PASSWORD").context("call pair password is missing")?;
    recovery::check_password(&password)?;
    let rt = tokio::runtime::Runtime::new()?;
    let state = rt.block_on(AppState::connect(settings))?;
    match env::args().nth(1).as_deref() {
        Some(mode @ ("seed" | "reset")) => {
            rt.block_on(prepare(&state, mode == "reset"))?;
            let mut a = provision(&rt, &state, A, &password)?;
            let mut b = provision(&rt, &state, B, &password)?;
            a.set_private_name("Call Device A")?;
            b.set_private_name("Call Device B")?;
            let qr = b.connection_code()?;
            let request = a.scan_connection_code(text(&qr["token"])?)?;
            b.accept_connection(text(&request["id"])?)?;
            println!("Call pair ready: {} and {}, connected", A.1, B.1);
        }
        Some("expires") => {
            let rows: Vec<(String, Option<chrono::DateTime<chrono::Utc>>)> = rt.block_on(
                sqlx::query_as("SELECT email, expires_at FROM accounts WHERE email IN ($1,$2)")
                    .bind(A.0)
                    .bind(B.0)
                    .fetch_all(&state.pool),
            )?;
            for (email, expires) in rows {
                println!("{email} expires {expires:?}");
            }
        }
        _ => anyhow::bail!("usage: staging_call_pair seed|reset|expires"),
    }
    Ok(())
}

async fn prepare(s: &AppState, reset: bool) -> Result<()> {
    let accounts: Vec<(String, bool)> =
        sqlx::query_as("SELECT id, synthetic FROM accounts WHERE email IN ($1, $2)")
            .bind(A.0)
            .bind(B.0)
            .fetch_all(&s.pool)
            .await?;
    ensure!(
        accounts.is_empty() || reset && accounts.iter().all(|(_, synthetic)| *synthetic),
        "call pair addresses already exist; reset only accepts the dedicated fixture accounts"
    );
    for (id, _) in accounts {
        socialhub_server::privacy::erase(s, &id)
            .await
            .map_err(|e| anyhow::anyhow!(e.detail))?;
    }
    Ok(())
}

fn provision(
    rt: &tokio::runtime::Runtime,
    s: &AppState,
    (email, name): (&str, &str),
    password: &str,
) -> Result<Device> {
    let id = uid();
    let code = format!("{:06}", rand::thread_rng().gen_range(0..1_000_000));
    let verifier = hash(format!("{id}{code}").as_bytes());
    rt.block_on(async {
        if s.settings.signup_email_allowlist {
            socialhub_server::signup_access::allow(s, email).await?;
        }
        sqlx::query(
            "INSERT INTO email_verifications (id,email,verifier,expires_at,attempts,used)
             VALUES ($1,$2,$3,now()+interval '10 minutes',0,false)",
        )
        .bind(&id)
        .bind(email)
        .bind(&verifier)
        .execute(&s.pool)
        .await?;
        Ok::<(), anyhow::Error>(())
    })?;
    let mut client = Device::native(API)?;
    client.signup(email, name, password, &id, &code)?;
    let updated = rt.block_on(
        sqlx::query(
            "UPDATE accounts SET plan='plus', profile_status='validated',
                             discovery_listed=false, message_requests_open=false,
                             second_factor='off',
                             expires_at=created_at+make_interval(days => $3)
          WHERE id=$1 AND email=$2 AND synthetic AND password_verifier IS NOT NULL",
        )
        .bind(text(&client.account["id"])?)
        .bind(email)
        .bind(LIFETIME_DAYS)
        .execute(&s.pool),
    )?;
    ensure!(
        updated.rows_affected() == 1,
        "call pair account was not flagged as a fixture"
    );
    client.publish_device()?;
    Ok(client)
}
