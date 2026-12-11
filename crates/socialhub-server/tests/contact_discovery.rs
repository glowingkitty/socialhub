mod common;
use common::*;
use serde_json::json;
use socialhub_server::limits::{check_contact_discovery, ContactDiscoveryLimits, Window};

#[test]
fn consent_is_off_by_default_and_can_be_revoked() {
    let system = System::new();
    let mut alice = system.user("alice", false);
    let mut bob = system.client();
    let email = format!("bob-{}@example.test", system.schema);
    let verification = bob
        .post_json("/auth/email/request", json!({ "email": email }))
        .unwrap();
    let id = field(&verification, "verification_id");
    bob.signup_with_contact_discovery(&email, "bob", PASSWORD, &id, &mailbox_code(&id), true)
        .unwrap();

    assert_eq!(
        alice.contact_discovery_settings().unwrap(),
        json!({ "enabled": false })
    );
    assert_eq!(
        alice.set_contact_discovery(true).unwrap(),
        json!({ "enabled": true })
    );
    assert_eq!(
        alice.contact_discovery_settings().unwrap(),
        json!({ "enabled": true })
    );
    assert_eq!(
        alice.set_contact_discovery(false).unwrap(),
        json!({ "enabled": false })
    );
    assert_eq!(
        bob.contact_discovery_settings().unwrap(),
        json!({ "enabled": true })
    );
    assert!(system.client().contact_discovery_settings().is_err());
}

#[test]
fn shared_quota_counts_units_atomically_across_device_account_and_global_windows() {
    let day = |max| Window::new(None, None, Some(max));
    let system = System::configured(|settings| {
        settings.limits.contact_discovery = ContactDiscoveryLimits {
            device: day(5),
            account: day(8),
            global: day(11),
        };
    });
    let spend = |account, device, units| {
        system.runtime.block_on(check_contact_discovery(
            &system.state,
            account,
            device,
            units,
        ))
    };

    spend("a", "1", 5).unwrap();
    assert_eq!(spend("a", "1", 1).unwrap_err().status.as_u16(), 429);
    assert_eq!(spend("a", "2", 4).unwrap_err().status.as_u16(), 429);
    spend("a", "2", 3).unwrap();
    assert!(spend("b", "1", 4).unwrap_err().retry_after.is_some());
    spend("b", "1", 3).unwrap();
    assert_eq!(spend("c", "1", 1).unwrap_err().status.as_u16(), 429);
    assert_eq!(spend("a", "1", 65).unwrap_err().status.as_u16(), 422);
}
