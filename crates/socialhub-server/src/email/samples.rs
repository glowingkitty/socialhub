//! One example of every email with made-up data: for the pictures and tests, and for the owner's
//! own inbox (`socialhub-server email-samples`, to the admin address only).

use super::{code, existing_account, optional, Code, Email};
use crate::{
    account_security::{alert_email, Alert},
    state::{AppState, Settings},
};
use chrono::{DateTime, TimeZone, Utc};
use serde_json::json;

const ID: &str = "00000000-0000-4000-8000-000000000001";

fn at() -> DateTime<Utc> {
    Utc.with_ymd_and_hms(2026, 12, 24, 18, 12, 0)
        .single()
        .unwrap_or_default()
}

/// Every email to people in `lang`: (name, email). `links` are the optional emails' links.
pub fn people(
    s: &Settings,
    lang: &str,
    links: impl Fn(optional::Kind) -> optional::Links,
) -> Vec<(&'static str, Email)> {
    let product = s.product_name.as_str();
    let alert = |alert, method| alert_email(lang, s, alert, "iphone", method, at());
    let step = |key: &str| crate::i18n::t(lang, key, &[]);
    vec![
        ("code-signup", code(lang, product, Code::Signup, "482916")),
        ("code-login", code(lang, product, Code::Login, "482916")),
        (
            "code-legacy-login",
            code(lang, product, Code::LegacyLogin, "482916"),
        ),
        (
            "code-new-email",
            code(lang, product, Code::NewEmail, "482916"),
        ),
        (
            "code-recovery",
            code(lang, product, Code::Recovery, "482916"),
        ),
        (
            "code-security",
            code(lang, product, Code::Security, "482916"),
        ),
        ("code-delete", code(lang, product, Code::Delete, "482916")),
        ("existing-account", existing_account(lang, s)),
        ("alert-new-device", alert(Alert::NewDevice, None)),
        (
            "alert-key-release",
            alert(Alert::KeyRelease, Some("email_code")),
        ),
        (
            "alert-password-changed",
            alert(Alert::PasswordChanged, None),
        ),
        ("alert-passkey-added", alert(Alert::PasskeyAdded, None)),
        ("alert-passkey-removed", alert(Alert::PasskeyRemoved, None)),
        (
            "alert-backup-codes-changed",
            alert(Alert::BackupCodesChanged, None),
        ),
        ("alert-backup-code-used", alert(Alert::BackupCodeUsed, None)),
        (
            "alert-recovery-key-changed",
            alert(Alert::RecoveryKeyChanged, None),
        ),
        (
            "alert-recovery-key-removed",
            alert(Alert::RecoveryKeyRemoved, None),
        ),
        (
            "alert-recovery-key-used",
            alert(Alert::RecoveryKeyUsed, None),
        ),
        (
            "alert-second-factor-changed",
            alert(Alert::SecondFactorChanged, None),
        ),
        ("alert-email-changed", alert(Alert::EmailChanged, None)),
        (
            "alert-second-factor-off",
            alert(Alert::SecondFactorOff, None),
        ),
        (
            "connection-request",
            crate::invite_links::request_email(lang, s)
                .optional(links(optional::Kind::ConnectionRequests)),
        ),
        (
            "plan-ending",
            crate::billing::promo_email(lang, s, at())
                .optional(links(optional::Kind::PlanReminders)),
        ),
        (
            "account-deleted",
            crate::privacy::deleted_email(lang, product, "example_name"),
        ),
        (
            "post-hidden",
            crate::strikes::notice_email(
                lang,
                s,
                ID,
                "post_hidden",
                ID,
                "spam",
                &step("server.nextStepFirst"),
            ),
        ),
        (
            "comment-hidden",
            crate::strikes::notice_email(
                lang,
                s,
                ID,
                "comment_hidden",
                ID,
                "harassment",
                &step("server.nextStepThird"),
            ),
        ),
        (
            "message-strike",
            crate::strikes::notice_email(
                lang,
                s,
                ID,
                "message_strike",
                ID,
                "harassment",
                &step("server.nextStepFirst"),
            ),
        ),
        (
            "account-frozen",
            crate::strikes::notice_email(
                lang,
                s,
                ID,
                "account_frozen",
                ID,
                "threat",
                &step("server.nextStepFrozen"),
            ),
        ),
        (
            "notice-receipt",
            crate::notices::receipt_email(lang, product, ID),
        ),
        (
            "notice-decision",
            crate::notices::decision_email(lang, product, ID, true, "Example note."),
        ),
        (
            "data-request-answer",
            crate::data_requests::answer_email(lang, product, ID, "Example answer."),
        ),
    ]
}

/// Every email to the admin (English).
pub fn admin(s: &Settings) -> Vec<(&'static str, Email)> {
    let product = s.product_name.as_str();
    let since = "2026-12-24 18:12:00 UTC";
    let texts = [
        (
            "admin-post-review",
            crate::moderation_flow::review_text(
                product,
                ID,
                "The automatic check could not finish, so a person will review it.",
            ),
        ),
        (
            "admin-priority-report",
            crate::reports::priority_text(product, ID, "post", ID, "threat"),
        ),
        (
            "admin-removal-request",
            crate::notices::admin_text(product, ID, "privacy"),
        ),
        (
            "admin-data-request",
            crate::data_requests::admin_text(product, ID, "question"),
        ),
        (
            "admin-suspension",
            crate::strikes::suspension_text(
                product,
                s.moderation.strike_days,
                ID,
                "example_name",
                &json!({"suspended_until":"2027-01-23T18:12:00Z","strikes":[{"created_at":"2026-12-24T18:12:00Z","category":"spam","reason":"Example reason","id":ID,"expires_at":"2027-01-23T18:12:00Z"}]}),
            ),
        ),
        (
            "admin-known-material",
            crate::csam::match_text(
                product,
                &crate::csam::Subject {
                    account: ID,
                    context: "public_post",
                    reference: ID,
                },
                &crate::csam::Outcome::default(),
                ID,
            ),
        ),
        (
            "admin-beta-digest",
            crate::beta_csam::digest_text(product, &[ID]),
        ),
        (
            "admin-provider-down",
            crate::provider_health::down_text(
                product,
                "sightengine",
                "quota",
                "Example answer",
                since,
            ),
        ),
        (
            "admin-provider-recovered",
            crate::provider_health::recovery_text(
                product,
                "sightengine",
                since,
                &json!({"queued":3,"done":3,"ai":1,"stale":0,"pending":0}),
            ),
        ),
        (
            "admin-push",
            (
                format!("{product}: a device's push keeps failing"),
                format!("Pushes to one iPhone device of account {ID} failed 5 times in a row.\n\nLast error: Example\n"),
            ),
        ),
    ];
    texts
        .into_iter()
        .map(|(name, (subject, body))| (name, Email::operator(product, &subject, &body)))
        .collect()
}

/// Send one "[Test]" example of every email to the admin's own address through the real
/// delivery: every type in English, the sign-up code in German too. Returns how many were
/// accepted. The unsubscribe links are the admin's own if that address has an account.
pub async fn send_to_admin(s: &AppState, only: Option<&str>) -> anyhow::Result<usize> {
    let to = s
        .settings
        .moderation
        .admin_email
        .clone()
        .ok_or_else(|| anyhow::anyhow!("SOCIALHUB_ADMIN_EMAIL is not set"))?;
    let mut account: Option<String> = None;
    if let Some(id) = sqlx::query_scalar::<_, String>("SELECT id FROM accounts WHERE email=$1")
        .bind(to.to_lowercase())
        .fetch_optional(&s.pool)
        .await?
    {
        account = Some(id);
    }
    let mut own = vec![];
    for kind in optional::KINDS {
        let links = match &account {
            Some(id) => optional::links(s, id, kind).await.ok().flatten(),
            None => None,
        };
        own.push(links.unwrap_or_else(|| optional::Links::example(&s.settings, kind)));
    }
    let links = |kind| {
        let i = optional::KINDS.iter().position(|k| *k == kind).unwrap_or(0);
        own[i].clone()
    };
    let mut emails = people(&s.settings, "en", links);
    // The layout is the same in every language; one German email shows it (the free Brevo plan
    // sends 300 emails a day in total).
    emails.extend(
        people(&s.settings, "de", links)
            .into_iter()
            .filter(|(name, _)| *name == "code-signup"),
    );
    emails.extend(admin(&s.settings));
    let mut sent = 0;
    for (name, email) in emails {
        if only.is_some_and(|only| only != name) {
            continue;
        }
        let id = format!("sample-{}", uuid::Uuid::new_v4());
        super::deliver(s, &to, &email.example(), &id, json!({"kind":"sample"}))
            .await
            .map_err(|e| anyhow::anyhow!("{name}: {} ({sent} sent before)", e.detail))?;
        sent += 1;
        tokio::time::sleep(std::time::Duration::from_millis(500)).await;
    }
    Ok(sent)
}
