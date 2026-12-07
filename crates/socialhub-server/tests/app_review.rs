mod common;

use common::*;
use serde_json::json;
use socialhub_server::authenticator::{ReviewCodeHash, REVIEW_EMAIL};

const TEST_CODE: &str = "012345";

fn settings(enabled: bool) -> System {
    System::configured(|s| {
        s.app_review_login = enabled;
        let salt = [42; 16];
        let mut digest = [0; 32];
        openssl::pkcs5::pbkdf2_hmac(
            TEST_CODE.as_bytes(),
            &salt,
            600_000,
            openssl::hash::MessageDigest::sha256(),
            &mut digest,
        )
        .unwrap();
        s.app_review_code_hash = Some(
            ReviewCodeHash::try_from(format!("{}:{}", hex::encode(salt), hex::encode(digest)))
                .unwrap(),
        );
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
    })
}

fn signup(s: &System, address: &str, name: &str) -> Sdk {
    let mut c = s.client();
    let (verification, code) = email_code(&mut c, address);
    c.signup(address, name, PASSWORD, &verification, &code)
        .unwrap();
    c
}

#[test]
fn review_login_is_exact_audited_and_requires_the_account_password() {
    let s = settings(true);
    let account = signup(&s, REVIEW_EMAIL, "reviewer");
    let other = "appreview-contact@socialhub.glowingkitty.com";
    signup(&s, other, "review_contact");
    let mut fresh = s.client();
    fail(
        fresh.fetch_authenticator_material(other, TEST_CODE),
        "invalid_authenticator_code",
    );
    fail(
        fresh.fetch_authenticator_material(REVIEW_EMAIL, "987654"),
        "invalid_authenticator_code",
    );
    let material = fresh
        .fetch_authenticator_material(REVIEW_EMAIL, TEST_CODE)
        .unwrap();
    assert!(fresh
        .login_with_material(REVIEW_EMAIL, &material, "wrong password")
        .is_err());
    fresh
        .login_with_material(REVIEW_EMAIL, &material, PASSWORD)
        .unwrap();
    assert_eq!(fresh.account["id"], account.account["id"]);
    let audit = fresh.key_releases().unwrap();
    assert_eq!(audit[0]["method"], "app_review");
    assert_eq!(audit[0]["outcome"], "released");
    assert_eq!(audit[1]["method"], "app_review");
    assert_eq!(audit[1]["outcome"], "denied");

    // The fixed code cannot be used at the email verification endpoint.
    assert_ne!(
        s.request(
            "POST",
            "/auth/key-material",
            None,
            json!({"email": REVIEW_EMAIL, "verification_id": "missing", "code": TEST_CODE}),
        )
        .status()
        .as_u16(),
        200
    );
}

#[test]
fn review_login_is_off_with_the_flag_disabled() {
    let s = settings(false);
    signup(&s, REVIEW_EMAIL, "reviewer");
    fail(
        s.client()
            .fetch_authenticator_material(REVIEW_EMAIL, TEST_CODE),
        "invalid_authenticator_code",
    );
}
