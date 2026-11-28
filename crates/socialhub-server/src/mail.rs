//! Transactional email outside sign-up codes: deletion confirmations and deletion codes.
//! Same delivery order as the sign-up code (`api::email_request`): Brevo, SMTP, and in
//! development the mailbox folder `.local/development-mailbox/<name>` (tests read it).
use crate::{
    error::{ApiError, Result},
    state::AppState,
};
use serde_json::json;

pub async fn send_email(
    s: &AppState,
    to: &str,
    subject: &str,
    body: &str,
    name: &str,
) -> Result<()> {
    if let Some(key) = &s.settings.brevo_api_key {
        let unavailable = |_| ApiError::new(503, "email_delivery_unavailable");
        let mut credential = reqwest::header::HeaderValue::from_str(key)
            .map_err(|_| ApiError::new(503, "email_delivery_unavailable"))?;
        credential.set_sensitive(true);
        reqwest::Client::builder()
            .timeout(std::time::Duration::from_secs(10))
            .redirect(reqwest::redirect::Policy::none())
            .build()
            .map_err(unavailable)?
            .post("https://api.brevo.com/v3/smtp/email")
            .header("api-key", credential)
            .header("content-type", "application/json")
            .body(
                json!({
                    "sender": {"email": s.settings.smtp_from, "name": s.settings.product_name},
                    "to": [{"email": to}],
                    "subject": subject,
                    "textContent": body,
                })
                .to_string(),
            )
            .send()
            .await
            .map_err(unavailable)
            .and_then(|response| {
                if response.status().is_success() {
                    Ok(())
                } else {
                    Err(ApiError::new(503, "email_delivery_unavailable"))
                }
            })?;
    } else if let Some(host) = &s.settings.smtp_host {
        use lettre::{
            transport::smtp::authentication::Credentials, AsyncSmtpTransport, AsyncTransport,
            Message, Tokio1Executor,
        };
        let message = Message::builder()
            .from(
                s.settings
                    .smtp_from
                    .parse()
                    .map_err(|_| ApiError::new(503, "email_delivery_unavailable"))?,
            )
            .to(to.parse().map_err(|_| ApiError::invalid("invalid_email"))?)
            .subject(subject)
            .body(body.to_owned())
            .map_err(|_| ApiError::new(503, "email_delivery_unavailable"))?;
        let relay = if s.settings.smtp_tls == "tls" {
            AsyncSmtpTransport::<Tokio1Executor>::relay(host)
        } else {
            AsyncSmtpTransport::<Tokio1Executor>::starttls_relay(host)
        };
        let mut transport = relay
            .map_err(|_| ApiError::new(503, "email_delivery_unavailable"))?
            .port(s.settings.smtp_port)
            .timeout(Some(std::time::Duration::from_secs(10)));
        if let Some(user) = &s.settings.smtp_user {
            transport = transport.credentials(Credentials::new(
                user.clone(),
                s.settings.smtp_password.clone().unwrap_or_default(),
            ))
        }
        transport
            .build()
            .send(message)
            .await
            .map_err(|_| ApiError::new(503, "email_delivery_unavailable"))?;
    } else if !s.settings.development {
        return Err(ApiError::new(503, "email_delivery_unavailable"));
    } else {
        use std::os::unix::fs::{DirBuilderExt, OpenOptionsExt};
        let dir = std::path::Path::new(".local/development-mailbox");
        std::fs::DirBuilder::new()
            .recursive(true)
            .mode(0o700)
            .create(dir)
            .map_err(|_| ApiError::new(500, "internal_error"))?;
        use std::io::Write;
        let mut f = std::fs::OpenOptions::new()
            .write(true)
            .create_new(true)
            .mode(0o600)
            .open(dir.join(name))
            .map_err(|_| ApiError::new(500, "internal_error"))?;
        f.write_all(
            json!({"email":to,"subject":subject,"body":body})
                .to_string()
                .as_bytes(),
        )
        .map_err(|_| ApiError::new(500, "internal_error"))?;
    }
    Ok(())
}
