//! Exact email approval for private preview signup.
use crate::error::{ApiError, Result};
use crate::AppState;

pub fn normalize_email(email: &str) -> anyhow::Result<String> {
    let email = email.trim().to_lowercase();
    anyhow::ensure!(
        email.len() <= 254 && email.parse::<lettre::Address>().is_ok(),
        "invalid_email"
    );
    Ok(email)
}

pub(crate) async fn require(state: &AppState, email: &str) -> Result<()> {
    if let Some(domain) = &state.settings.signup_email_domain {
        let address: lettre::Address = email
            .parse()
            .map_err(|_| ApiError::invalid("invalid_email"))?;
        if address.domain() != domain {
            return Err(ApiError::new(403, "signup_email_domain_not_allowed"));
        }
    }
    if state.settings.signup_email_allowlist {
        let allowed: bool =
            sqlx::query_scalar("SELECT EXISTS (SELECT 1 FROM signup_allowed WHERE email_key=$1)")
                .bind(crate::security::email_key(email))
                .fetch_one(&state.pool)
                .await?;
        if !allowed {
            return Err(ApiError::new(403, "signup_email_not_allowed"));
        }
    }
    Ok(())
}

/// The open beta's cap (`signup_cap`): a new email account only while fewer than the cap exist.
/// An address that already has an account always passes (log in, a new device, recovery).
pub(crate) async fn require_room(state: &AppState, email: &str) -> Result<()> {
    let Some(cap) = state.settings.signup_cap else {
        return Ok(());
    };
    let mut c = state.pool.acquire().await?;
    let existing: bool = sqlx::query_scalar("SELECT EXISTS(SELECT 1 FROM accounts WHERE email=$1)")
        .bind(email)
        .fetch_one(&mut *c)
        .await?;
    if existing {
        return Ok(());
    }
    let accounts: i64 = sqlx::query_scalar("SELECT count(*) FROM accounts WHERE email IS NOT NULL")
        .fetch_one(&mut *c)
        .await?;
    if accounts as u64 >= cap {
        return Err(ApiError::new(403, "signup_full"));
    }
    Ok(())
}

/// Approve an address (stored only as a keyed hash, so it cannot be listed back).
pub async fn allow(state: &AppState, email: &str) -> Result<()> {
    sqlx::query("INSERT INTO signup_allowed(email_key) VALUES($1) ON CONFLICT DO NOTHING")
        .bind(crate::security::email_key(email))
        .execute(&state.pool)
        .await?;
    Ok(())
}
pub async fn remove(state: &AppState, email: &str) -> Result<()> {
    sqlx::query("DELETE FROM signup_allowed WHERE email_key=$1")
        .bind(crate::security::email_key(email))
        .execute(&state.pool)
        .await?;
    Ok(())
}
pub async fn allowed(state: &AppState, email: &str) -> Result<bool> {
    Ok(
        sqlx::query_scalar("SELECT EXISTS (SELECT 1 FROM signup_allowed WHERE email_key=$1)")
            .bind(crate::security::email_key(email))
            .fetch_one(&state.pool)
            .await?,
    )
}
