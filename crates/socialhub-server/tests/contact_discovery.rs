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
    assert_eq!(
        bob.get("/me/export").unwrap()["identity"]["contact_discovery"],
        true
    );
    assert!(system.client().contact_discovery_settings().is_err());
}

#[test]
fn signed_guest_upgrade_persists_consent_and_can_use_device_quota() {
    use socialhub_crypto::contact_discovery::DiscoveryKey;

    let seed = [18; 32];
    let system = System::configured(|settings| {
        settings.anonymous_pow_bits = 0;
        settings.contact_discovery_seed = Some(hex::encode(seed));
    });
    let mut guest = system.client();
    guest.prepare_anonymous(PASSWORD).unwrap();
    guest.register_anonymous("cli").unwrap();
    assert!(guest.contact_discovery_settings().is_err());
    let email = format!("guest-{}@example.test", system.schema);
    let verification = guest.request_email_code(&email).unwrap();
    let id = field(&verification, "verification_id");
    guest
        .upgrade_with_contact_discovery(&email, "opted_guest", &id, &mailbox_code(&id), true)
        .unwrap();
    assert_eq!(
        guest.contact_discovery_settings().unwrap(),
        json!({ "enabled": true })
    );
    let key = DiscoveryKey::from_seed(&seed).unwrap();
    assert_eq!(
        guest
            .evaluate_discovery_handles(&["synthetic"], &key.public_key())
            .unwrap(),
        [key.enrolled_digest(b"synthetic").unwrap()]
    );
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

#[test]
fn the_evaluator_receives_only_blinded_points_and_requires_a_known_device() {
    use socialhub_client_core::{
        contact_discovery::{phone_input, BucketEntry, BucketLookup},
        encoded,
    };
    use socialhub_crypto::contact_discovery::DiscoveryKey;
    use std::collections::BTreeMap;

    let seed = [12; 32];
    let system = System::configured(|settings| {
        settings.contact_discovery_seed = Some(hex::encode(seed));
    });
    let mut alice = system.user("alice", false);
    let canonical = phone_input("+1 (202) 555-0123").unwrap();
    let key = DiscoveryKey::from_seed(&seed).unwrap();
    let digest = key.enrolled_digest(canonical.as_bytes()).unwrap();
    alice.transport.sent.clear();
    let first = alice
        .evaluate_discovery_handles(&[&canonical], &key.public_key())
        .unwrap();
    let second = alice
        .evaluate_discovery_handles(&[&canonical], &key.public_key())
        .unwrap();
    assert_eq!(first, [digest]);
    assert_eq!(second, [digest]);
    let requests = &alice.transport.sent;
    assert_eq!(requests.len(), 2);
    assert_ne!(requests[0], requests[1]);
    for request in requests {
        assert!(request.starts_with("/contact-discovery/evaluate "));
        assert!(request.contains("\"blinded\":["));
        assert!(!request.contains("12025550123"));
        assert!(!request.contains("contact-handle"));
        assert!(!request.contains(&encoded(digest)));
        assert!(!request.contains(&hex::encode(digest)));
    }
    struct LocalBucket([u8; 32]);
    impl BucketLookup for LocalBucket {
        type Connect = &'static str;
        fn fetch(
            &mut self,
            indices: &[u16],
        ) -> anyhow::Result<BTreeMap<u16, Vec<BucketEntry<Self::Connect>>>> {
            assert_eq!(indices, [u16::from(self.0[0])]);
            Ok(BTreeMap::from([(
                indices[0],
                vec![BucketEntry {
                    digest: self.0,
                    connect: "consent-capability",
                }],
            )]))
        }
    }
    alice.complete_contact_discovery_check().unwrap();
    assert!(!alice.contact_discovery_due());
    let saved = alice
        .contact_import_form(
            None,
            &json!({
                "name": "Anna Synthetic",
                "phone": "+12025550123"
            }),
            None,
        )
        .unwrap();
    assert!(alice.contact_discovery_due());
    let local_handles = alice.saved_discovery_handles().unwrap();
    assert_eq!(local_handles, [(saved.clone(), canonical.clone())]);
    let matches = alice
        .discover_contacts(
            local_handles,
            &key.public_key(),
            8,
            &mut LocalBucket(digest),
        )
        .unwrap();
    assert_eq!(matches.len(), 1);
    assert_eq!(matches[0].contact_id, saved);
    assert_eq!(matches[0].connect, "consent-capability");
    let request = alice.transport.sent.last().unwrap();
    assert!(!request.contains(&saved));
    assert!(!request.contains("Anna Synthetic"));
    alice.wall_clock = || 2000;
    alice.complete_contact_discovery_check().unwrap();
    assert!(!alice.contact_discovery_due());
    alice.wall_clock = || 2000 + 7 * 24 * 60 * 60 * 1000;
    assert!(alice.contact_discovery_due());

    assert!(system
        .client()
        .evaluate_discovery_handles(&[&canonical], &key.public_key())
        .is_err());
}
