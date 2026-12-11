//! The language emails and push texts are written in (docs/i18n.md): the account's setting
//! (`PUT /settings/language`, sent by the apps through the core's `language` op), and before
//! sign-in the request's `language` field or `Accept-Language`. English is the fallback.
mod common;
use common::*;
use serde_json::{json, Value};
use socialhub_apple_core::AppleCore;
use std::path::PathBuf;

/// The development mailbox entry `id` (removed after reading).
fn mail(id: &str) -> Value {
    let path = [
        PathBuf::from("../../.local/development-mailbox"),
        PathBuf::from(".local/development-mailbox"),
    ]
    .into_iter()
    .map(|p| p.join(id))
    .find(|p| p.is_file())
    .expect("development mailbox entry");
    let mail: Value = serde_json::from_slice(&std::fs::read(&path).unwrap()).unwrap();
    std::fs::remove_file(path).unwrap();
    mail
}

#[test]
fn the_account_language_is_validated_stored_and_used_for_emails() {
    let s = System::new();
    let mut ada = s.user("ada", false);
    assert_eq!(
        ada.get("/settings/language").unwrap()["language"],
        Value::Null
    );
    // A regional tag is stored as its language.
    let set = put(&mut ada, "/settings/language", json!({"language":"de-AT"})).unwrap();
    assert_eq!(set["language"], "de");
    let mut languages = set["languages"].as_array().unwrap().clone();
    languages.sort_by(|a, b| a.as_str().cmp(&b.as_str()));
    assert_eq!(languages, vec![json!("de"), json!("en")]);
    assert_eq!(ada.get("/settings/language").unwrap()["language"], "de");
    fail(
        put(&mut ada, "/settings/language", json!({"language":"tlh"})),
        "invalid_language",
    );
    assert_eq!(
        s.json("SELECT to_json(language) FROM accounts WHERE username='ada'"),
        json!("de")
    );

    // Emails to the account use it.
    let sent = ada
        .post_json("/me/security/reauth/email-code", json!({}))
        .unwrap();
    let m = mail(&field(&sent, "verification_id"));
    assert_eq!(m["subject"], "Dein SocialHub-Sicherheitscode");
    assert!(m["body"]
        .as_str()
        .unwrap()
        .starts_with("Dein Code, um eine Sicherheitsänderung in SocialHub zu bestätigen: "));

    // The core's setter stores it too; `null` is English again.
    assert_eq!(ada.set_language("en").unwrap()["language"], "en");
    fail(ada.set_language("fr"), "invalid_language");
    assert_eq!(ada.language, "en");
    let set = put(&mut ada, "/settings/language", json!({"language":null})).unwrap();
    assert_eq!(set["language"], Value::Null);
    let sent = ada
        .post_json("/me/security/reauth/email-code", json!({}))
        .unwrap();
    assert_eq!(
        mail(&field(&sent, "verification_id"))["subject"],
        "SocialHub security code"
    );

    // Only a signed-in device can set it.
    fail(
        put(
            &mut s.client(),
            "/settings/language",
            json!({"language":"de"}),
        ),
        "authentication_required",
    );
}

#[test]
fn the_signup_code_email_uses_the_requests_language() {
    let s = System::new();
    // The core sends the app's language as Accept-Language before there is an account.
    let mut c = s.client();
    assert_eq!(c.set_language("de").unwrap(), json!({}));
    let sent = c.request_email_code(&email(&s, "neu")).unwrap();
    let m = mail(&field(&sent, "verification_id"));
    assert_eq!(m["subject"], "Dein SocialHub-Bestätigungscode");
    assert!(m["body"]
        .as_str()
        .unwrap()
        .contains(m["code"].as_str().unwrap()));

    // A `language` field wins over the header.
    let sent = c
        .post_json(
            "/auth/email/request",
            json!({"email": email(&s, "explicit"), "language": "en"}),
        )
        .unwrap();
    let m = mail(&field(&sent, "verification_id"));
    assert_eq!(m["subject"], "SocialHub verification code");

    // An unsupported language writes English, byte for byte as before.
    let mut other = s.client();
    other.language = "es".into();
    let sent = other.request_email_code(&email(&s, "nieuw")).unwrap();
    let m = mail(&field(&sent, "verification_id"));
    assert_eq!(m["subject"], "SocialHub verification code");
    assert_eq!(
        m["body"],
        format!(
            "Your SocialHub verification code: {}\n\nIt expires in 10 minutes. If you did not request it, ignore this email.",
            m["code"].as_str().unwrap()
        )
    );
}

#[test]
fn the_apps_language_op_reaches_the_account() {
    let s = System::new();
    let mut core = AppleCore::new(&s.base).unwrap();
    let address = email(&s, "lena");
    // Before sign-in the core only remembers it.
    assert_eq!(
        core.call("language", &json!({"language":"de"}), None)
            .unwrap(),
        json!({})
    );
    let sent = core
        .call("email_code", &json!({"email": address}), None)
        .unwrap();
    let m = mail(&field(&sent, "verification_id"));
    assert_eq!(m["subject"], "Dein SocialHub-Bestätigungscode");
    core.call(
        "signup",
        &json!({"email":address,"username":"lena","password":PASSWORD,
                "verification_id":field(&sent, "verification_id"),"code":m["code"]}),
        None,
    )
    .unwrap();
    let set = core
        .call("language", &json!({"language":"en"}), None)
        .unwrap();
    assert_eq!(set["language"], "en");
    assert_eq!(
        s.json("SELECT to_json(language) FROM accounts WHERE username='lena'"),
        json!("en")
    );
    assert!(core
        .call("language", &json!({"language":"not a language"}), None)
        .is_err());
}
