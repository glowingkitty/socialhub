//! The open beta (owner decision, 29 Nov 2026; docs/specs/staging-deploy.md): anyone can sign up
//! with any address until `signup_cap` email accounts exist, then new addresses get
//! `signup_full` while existing accounts keep logging in. The first signups get the launch promo.
mod common;
use common::*;
use serde_json::json;

#[test]
fn signup_is_open_to_any_address_until_the_cap_then_says_the_beta_is_full() {
    let s = System::configured(|settings| {
        settings.signup_cap = Some(2);
        settings.signup_email_allowlist = false;
        settings.signup_email_domain = None;
        settings.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
    });
    let mut ana = s.user("ana", false);
    let _ben = s.user("ben", false);
    // Both got the launch gift (Plus for 30 days).
    assert_eq!(ana.post_quota().unwrap()["plan"], "plus");

    // The third new address is refused at the email-code request, before any mail is sent.
    let mut cleo = s.client();
    let email = format!("cleo-{}@another-domain.test", "x");
    fail(
        cleo.post_json("/auth/email/request", json!({ "email": email })),
        "signup_full",
    );
    assert_eq!(
        s.count("SELECT count(*) FROM accounts WHERE email IS NOT NULL"),
        2
    );

    // An existing account still logs in on a new device.
    let mut again = s.client();
    sign_in(&mut again, &email_of(&s, "ana"), PASSWORD).unwrap();

    // Raising the cap (one config value) opens room again.
    let open = System::configured(|settings| settings.signup_cap = None);
    let mut dora = open.client();
    dora.post_json(
        "/auth/email/request",
        json!({ "email": "dora@any-domain.test" }),
    )
    .unwrap();
}

fn email_of(s: &System, name: &str) -> String {
    email(s, name)
}
