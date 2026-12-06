//! Post-quantum readiness end to end (docs/reports/post-quantum.md): every account publishes a
//! signed hybrid identity, grants to it are X-Wing (grant v2), nothing on the server can make a
//! client fall back to X25519-only grants, older accounts migrate at sign-in, pairing seals the
//! master key with X-Wing behind a short link commitment, and chats use the hybrid MLS suite and
//! move older chats to it when they are re-established.
mod common;
use common::*;
use serde_json::{json, Value};
use socialhub_client_core::{canonical, crypto, encoded, pq};

fn purpose(name: &str, mut fields: Value) -> Value {
    fields["purpose"] = json!(name);
    fields
}

fn grant_versions(s: &System, recipient: &str) -> Value {
    s.json(&format!(
        "SELECT coalesce(json_agg(DISTINCT (packet->'message'->'grant'->>'v')), '[]'::json)
         FROM audience_grants WHERE recipient_id='{recipient}'"
    ))
}

fn bundle_update(c: &mut Sdk, bundle: &Value) -> anyhow::Result<Value> {
    let message = purpose(
        "bundle-update",
        json!({"account_id":c.account["id"],"expected_revision":c.revision,"bundle":bundle}),
    );
    let body =
        json!({"expected_revision":c.revision,"bundle":bundle,"signature":c.sign(&message,true)?});
    put(c, "/me/bundle", body)
}

#[test]
fn every_account_publishes_a_verified_immutable_pq_identity() {
    let s = System::new();
    let mut a = s.user_adapter("pq_owner", true, "openmls-pq");
    let identity = a.bundle["pq"].clone();
    assert_eq!(identity["kem"], "x-wing");
    assert_eq!(identity["sig"], "ml-dsa-65");
    pq::verify_person(
        &json!({"id":a.account["id"],"auth_public_key":a.bundle["auth_public_key"],
        "signing_public_key":a.bundle["signing_public_key"],
        "receiving_public_key":a.bundle["receiving_public_key"],"pq":identity}),
    )
    .unwrap();
    let me = id(&a.account);
    assert_eq!(
        s.json(&format!(
            "SELECT pq_identity::json FROM accounts WHERE id='{me}'"
        )),
        identity
    );
    // A second account: its identity is used for the forgeries below.
    let mut b = s.user_adapter("pq_viewer", true, "openmls-pq");

    // Once set it can't be dropped (a downgrade) or replaced, even by the account itself.
    let mut stripped = a.bundle.clone();
    stripped.as_object_mut().unwrap().remove("pq");
    fail(
        bundle_update(&mut a, &stripped),
        "409: identity_migration_required",
    );
    let mut forged = a.bundle.clone();
    let other = b.bundle["pq"].clone();
    forged["pq"] = other;
    fail(bundle_update(&mut a, &forged), "invalid_pq_identity");
    // A binding for different classical keys never verifies.
    let mut moved = a.bundle.clone();
    moved["pq"]["receiving_public_key"] = b.bundle["pq"]["receiving_public_key"].clone();
    fail(bundle_update(&mut a, &moved), "invalid_pq_identity");
    // Others see it with the public identity: here a connection.
    connect(&mut b, &mut a);
    assert_eq!(b.person(&me).unwrap()["pq"], identity);
}

#[test]
fn grants_are_hybrid_and_a_server_that_hides_the_pq_identity_cannot_downgrade_them() {
    let s = System::new();
    let mut a = s.user_adapter("pq_author", true, "openmls-pq");
    let mut b = s.user_adapter("pq_reader", true, "openmls-pq");
    connect(&mut a, &mut b);
    b.share_audiences().unwrap();
    // Every audience grant either way is sealed under a link key that went out in an X-Wing
    // grant (one per connection).
    assert_eq!(grant_versions(&s, &id(&b.account)), json!(["3"]));
    assert_eq!(grant_versions(&s, &id(&a.account)), json!(["3"]));
    assert_eq!(
        s.json("SELECT json_agg(DISTINCT (packet->'message'->'grant'->>'v')) FROM audience_links WHERE pq"),
        json!(["2"])
    );
    assert_eq!(
        s.count("SELECT count(*) FROM audience_links WHERE NOT pq"),
        0
    );
    let post = a.post("sealed for the met audience", "met", None).unwrap();
    assert_eq!(
        post_body(&mut b, &id(&post))["text"],
        "sealed for the met audience"
    );

    // The server stops publishing b's PQ identity: a still seals to the pinned X-Wing key and
    // refuses to accept a different receiving key for b.
    let bid = id(&b.account);
    s.sql(&format!(
        "UPDATE accounts SET pq_identity=NULL WHERE id='{bid}'"
    ));
    let hidden = a.person(&bid).unwrap();
    assert!(hidden["pq"].is_object(), "the pinned PQ identity is kept");
    let classical = pq::classical_fields(&hidden);
    let grant = a
        .wrap_for(&classical, &json!(encoded([7u8; 32])), &json!({"t":1}))
        .unwrap();
    assert_eq!(grant["v"], 2);
    // A different receiving key for b (not a's own: that one only ever seals to a).
    let mut swapped = classical.clone();
    swapped["receiving_public_key"] =
        crypto(json!({}), "receiving_keypair").unwrap()["public_key"].clone();
    fail(
        a.wrap_for(&swapped, &json!(encoded([7u8; 32])), &json!({"t":1})),
        "identity_changed",
    );
    // A person who never had a PQ identity still gets a classical grant (older accounts).
    let legacy = json!({"id":"legacy","receiving_public_key":b.bundle["receiving_public_key"]});
    assert_eq!(
        a.wrap_for(&legacy, &json!(encoded([7u8; 32])), &json!({"t":1}))
            .unwrap()["v"],
        1
    );
}

#[test]
fn an_account_from_before_pq_identities_migrates_at_its_next_sign_in() {
    let s = System::new();
    let a = s.user("pq_legacy", false);
    let me = id(&a.account);
    // Rebuild the account as an older client made it: no PQ keys in the vault or the bundle.
    let mut vault = a.vault.clone();
    let v = vault.as_object_mut().unwrap();
    v.remove("receiving_pq");
    v.remove("signing_pq");
    let mut bundle = a.bundle.clone();
    bundle.as_object_mut().unwrap().remove("pq");
    bundle["encrypted_vault"] = crypto(
        json!({"key":a.master,"plaintext":encoded(canonical(&vault).unwrap()),
            "context":purpose("account-vault",json!({"account_id":me}))}),
        "seal",
    )
    .unwrap();
    s.sql(&format!(
        "UPDATE accounts SET bundle='{bundle}'::json, pq_identity=NULL WHERE id='{me}'"
    ));
    // A peer's grant made while the account was classical (v1) keeps opening afterwards.
    let old_grant = crypto(
        json!({"public_key":a.bundle["receiving_public_key"],"key":encoded([9u8; 32]),"context":{"t":1}}),
        "grant_wrap",
    )
    .unwrap();
    assert_eq!(old_grant["v"], 1);

    let mut fresh = s.client();
    sign_in(&mut fresh, a.email.as_str().unwrap(), PASSWORD).unwrap();
    let identity = fresh.bundle["pq"].clone();
    assert!(identity.is_object(), "migrated at sign-in");
    assert_eq!(
        s.json(&format!(
            "SELECT pq_identity::json FROM accounts WHERE id='{me}'"
        )),
        identity
    );
    assert_eq!(
        fresh.open_grant(&old_grant, &json!({"t":1})).unwrap(),
        json!(encoded([9u8; 32]))
    );
    // Another device signing in later adopts the same keys instead of minting new ones.
    let mut second = s.client();
    sign_in(&mut second, a.email.as_str().unwrap(), PASSWORD).unwrap();
    assert_eq!(second.bundle["pq"], identity);
    assert_eq!(
        second.vault["receiving_pq"]["public_key"],
        identity["receiving_public_key"]
    );
}

#[test]
fn pairing_links_carry_a_key_commitment_and_the_master_key_travels_hybrid() {
    let s = System::new();
    let mut a = s.user("pq_pair_owner", false);
    let mut fresh = s.client();
    let pairing = fresh.start_pairing().unwrap();
    let fragment = pairing.url.split_once('#').unwrap().1.to_owned();
    let link: std::collections::BTreeMap<String, String> =
        url::form_urlencoded::parse(fragment.as_bytes())
            .into_owned()
            .collect();
    let commitment = link["receiving_public_key"].clone();
    assert!(commitment.starts_with("sha256:"));
    assert!(
        pairing.url.len() < 200,
        "QR-sized link: {}",
        pairing.url.len()
    );
    // A link whose commitment doesn't match the stored key is refused.
    let wrong = format!("sha256:{}", "A".repeat(43));
    fail(a.approve_pairing(&pairing.id, &wrong), "invalid_pairing");
    // Both screens show the same code, computed over the full X-Wing key.
    assert_eq!(
        a.pairing_code(&pairing.id, &commitment).unwrap(),
        pairing.code
    );
    // Typing the code instead: the core checks the server's key against the typed code and
    // hands back the same commitment; a wrong code is refused.
    let typed = pairing.code.to_ascii_uppercase();
    let looked_up = a
        .lookup_pairing(&format!("{}-{}-{}", &typed[..4], &typed[4..8], &typed[8..]))
        .unwrap();
    assert_eq!(looked_up["receiving_public_key"], commitment);
    a.approve_pairing(&pairing.id, &commitment).unwrap();
    let packet = s.json(&format!(
        "SELECT approved_packet FROM device_pairs WHERE id='{}'",
        pairing.id
    ));
    assert_eq!(packet["message"]["envelope"]["v"], 2);
    assert_eq!(packet["message"]["envelope"]["kem"], "x-wing");
    let approval = fresh.poll_pairing(&pairing).unwrap().unwrap();
    fresh
        .finish_pairing(&pairing, &approval, "local device password 2026")
        .unwrap();
    assert_eq!(fresh.master, a.master);

    // Downgrade: an X-Wing pairing device never accepts an X25519-only envelope.
    let mut swapped = approval.clone();
    let classical = crypto(
        json!({"public_key":a.bundle["receiving_public_key"],"key":encoded([1u8; 32]),
            "context":packet["message"]["context"]}),
        "grant_wrap",
    )
    .unwrap();
    swapped["packet"]["message"]["envelope"] = classical;
    let mut again = s.client();
    fail(
        again.accept_pairing(
            &pairing.id,
            &pairing.keys,
            &swapped,
            "local device password 2026",
        ),
        "",
    );
}

#[test]
fn new_chats_use_the_hybrid_suite_and_old_chats_move_to_it_on_recovery() {
    let s = System::new();
    let mut a = s.user_adapter("pq_chat_a", true, "openmls-pq");
    let mut b = s.user_adapter("pq_chat_b", true, "openmls-pq");
    b.publish_device().unwrap();
    let chat = a.create_chat(&[id(&b.account)]).unwrap();
    assert_eq!(
        s.json(&format!(
            "SELECT to_json(adapter) FROM conversations WHERE id='{chat}'"
        )),
        "openmls-pq"
    );
    b.sync_chat(&chat).unwrap();
    a.send_chat(&chat, "hybrid hello").unwrap();
    assert_eq!(messages(&mut b, &chat), ["hybrid hello"]);
    // The UI label ("Post-quantum end-to-end encrypted") comes from each device's own group.
    assert!(listed_pq(&mut a, &chat) && listed_pq(&mut b, &chat));

    // A chat from before: classical suite, made by a device on the classical adapter.
    let mut old = s.user_adapter("pq_chat_old", true, "openmls");
    let classic = old.create_chat(&[id(&b.account)]).unwrap();
    b.sync_chat(&classic).unwrap();
    old.send_chat(&classic, "classical hello").unwrap();
    assert!(!listed_pq(&mut old, &classic) && !listed_pq(&mut b, &classic));
    // A server claiming the hybrid suite doesn't change the label of a device with the group.
    s.sql(&format!(
        "UPDATE conversations SET adapter='openmls-pq' WHERE id='{classic}'"
    ));
    assert!(!listed_pq(&mut b, &classic));
    s.sql(&format!(
        "UPDATE conversations SET adapter='openmls' WHERE id='{classic}'"
    ));
    // A classical member device can't be put into a hybrid group, so recovery keeps the
    // suite while any member lacks hybrid packages...
    let mut stuck = s.user_adapter("pq_chat_c", true, "openmls");
    // An older client: no PQ identity, so it publishes classical packages only.
    stuck.bundle.as_object_mut().unwrap().remove("pq");
    s.sql(&format!(
        "UPDATE accounts SET pq_identity=NULL, bundle=(bundle::jsonb - 'pq')::json WHERE id='{}'",
        id(&stuck.account)
    ));
    stuck.publish_device().unwrap();
    let mixed = old.create_chat(&[id(&stuck.account)]).unwrap();
    stuck.sync_chat(&mixed).unwrap();
    old.adapter = "openmls-pq".into();
    old.publish_device().unwrap();
    // Re-adding members takes fresh key packages.
    b.publish_device().unwrap();
    stuck.publish_device().unwrap();
    assert_eq!(old.recover_chat(&mixed).unwrap()["adapter"], "openmls");
    // Someone on an outdated app keeps the whole chat "End-to-end encrypted".
    assert!(!listed_pq(&mut old, &mixed) && !listed_pq(&mut stuck, &mixed));
    // ...and moves to it when everyone has them. The move is one way.
    assert_eq!(old.recover_chat(&classic).unwrap()["adapter"], "openmls-pq");
    assert_eq!(b.sync_chat(&classic).unwrap()["live_state"], "ready");
    old.send_chat(&classic, "now hybrid").unwrap();
    b.send_chat(&classic, "reply in hybrid").unwrap();
    let seen = messages(&mut old, &classic);
    assert!(seen.ends_with(&["now hybrid".to_owned(), "reply in hybrid".to_owned()]));
    // Once everyone has updated the label follows, on every member device.
    assert!(listed_pq(&mut old, &classic) && listed_pq(&mut b, &classic));
    fail(
        put(
            &mut old,
            &format!("/chats/{classic}/adapter"),
            json!({"adapter":"openmls"}),
        ),
        "invalid_adapter",
    );
    fail(
        put(
            &mut b,
            &format!("/chats/{mixed}/adapter"),
            json!({"adapter":"openmls-pq"}),
        ),
        "",
    );
}

/// `post_quantum` of `chat` in this device's chat list (what the apps show).
fn listed_pq(c: &mut Sdk, chat: &str) -> bool {
    let list = c.chat_list().unwrap();
    let entry = list["chats"]
        .as_array()
        .unwrap()
        .iter()
        .find(|e| e["id"] == chat)
        .cloned()
        .expect("chat listed");
    entry["post_quantum"].as_bool().expect("post_quantum flag")
}

/// Remove an account's PQ keys as an older client would have made it (vault and bundle), so
/// its next sign-in runs the migration.
fn make_legacy(s: &System, c: &Sdk) {
    let me = id(&c.account);
    let mut vault = c.vault.clone();
    let v = vault.as_object_mut().unwrap();
    v.remove("receiving_pq");
    v.remove("signing_pq");
    let mut bundle = c.bundle.clone();
    bundle.as_object_mut().unwrap().remove("pq");
    bundle["encrypted_vault"] = crypto(
        json!({"key":c.master,"plaintext":encoded(canonical(&vault).unwrap()),
            "context":purpose("account-vault",json!({"account_id":me}))}),
        "seal",
    )
    .unwrap();
    s.sql(&format!(
        "UPDATE accounts SET bundle='{bundle}'::json, pq_identity=NULL WHERE id='{me}'"
    ));
}

#[test]
fn connections_learn_a_migrated_peers_pq_identity() {
    let s = System::new();
    let mut a = s.user_adapter("pq_mig_a", true, "openmls-pq");
    let mut b = s.user_adapter("pq_mig_b", true, "openmls-pq");
    connect(&mut a, &mut b);
    let aid = id(&a.account);
    // b pinned a before a had a PQ identity; a then migrates on another device.
    b.state["peers"][&aid].as_object_mut().unwrap().remove("pq");
    make_legacy(&s, &a);
    let mut fresh = s.client();
    fresh.adapter = "openmls-pq".into();
    sign_in(&mut fresh, a.email.as_str().unwrap(), PASSWORD).unwrap();
    let identity = fresh.bundle["pq"].clone();
    assert!(identity.is_object());
    // b's next connection sync picks the new identity up (the server bumped the connection)…
    b.connections_synced().unwrap();
    assert_eq!(b.state["peers"][&aid]["pq"], identity);
    // …and grants to a are hybrid from then on, to a's new key.
    let grant = b
        .wrap_for(
            &pq::classical_fields(&b.state["peers"][&aid].clone()),
            &json!(encoded([5u8; 32])),
            &json!({"t":1}),
        )
        .unwrap();
    assert_eq!(grant["v"], 2);
    assert_eq!(
        fresh.open_grant(&grant, &json!({"t":1})).unwrap(),
        json!(encoded([5u8; 32]))
    );
}

#[test]
fn classical_fallback_packages_stay_few_and_chats_with_older_clients_stay_classical() {
    let s = System::new();
    let mut a = s.user_adapter("pq_pool_a", true, "openmls-pq");
    for _ in 0..5 {
        a.publish_device().unwrap();
    }
    let aid = id(&a.account);
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM device_packages WHERE account_id='{aid}' AND adapter='openmls' AND claimed_by IS NULL"
        )),
        2
    );
    assert!(
        s.count(&format!(
            "SELECT count(*) FROM device_packages WHERE account_id='{aid}' AND adapter='openmls-pq' AND claimed_by IS NULL"
        )) >= 5
    );
    // Someone whose account has no PQ identity yet (an older client) gets a classical chat.
    let mut old = s.user_adapter("pq_pool_old", true, "openmls");
    old.bundle.as_object_mut().unwrap().remove("pq");
    old.publish_device().unwrap();
    s.sql(&format!(
        "UPDATE accounts SET pq_identity=NULL, bundle=(bundle::jsonb - 'pq')::json WHERE id='{}'",
        id(&old.account)
    ));
    let chat = a.create_chat(&[id(&old.account)]).unwrap();
    assert_eq!(
        s.json(&format!(
            "SELECT to_json(adapter) FROM conversations WHERE id='{chat}'"
        )),
        "openmls"
    );
    old.sync_chat(&chat).unwrap();
    a.send_chat(&chat, "classical for an older client").unwrap();
    assert_eq!(messages(&mut old, &chat), ["classical for an older client"]);
}

#[test]
fn rotations_reuse_one_hybrid_link_per_reader_and_the_server_checks_every_link_grant() {
    let s = System::new();
    let mut a = s.user_adapter("link_author", true, "openmls-pq");
    let mut b = s.user_adapter("link_reader", true, "openmls-pq");
    let mut c = s.user_adapter("link_other", true, "openmls-pq");
    connect(&mut a, &mut b);
    connect(&mut a, &mut c);
    a.share_audiences().unwrap();
    let aid = id(&a.account);
    let links = format!("SELECT count(*) FROM audience_links WHERE owner_id='{aid}'");
    assert_eq!(s.count(&links), 2, "one link per connection");
    let first = a.post("before the removal", "met", None).unwrap();
    assert_eq!(post_body(&mut b, &id(&first))["text"], "before the removal");

    // Removing c rotates the met key: b's new grant reuses b's link (no new KEM grant), and the
    // new version still counts as post-quantum.
    delete(&mut a, &format!("/connections/{}", id(&c.account))).unwrap();
    a.share_audiences().unwrap();
    assert_eq!(s.count(&links), 2);
    let after = a.post("after the removal", "met", None).unwrap();
    assert_eq!(post_body(&mut b, &id(&after))["text"], "after the removal");
    assert_eq!(
        s.count(&format!("SELECT count(*) FROM audience_epochs WHERE owner_id='{aid}' AND kind='met' AND signed_manifest->'message'->>'pq'='true'")),
        2
    );
    assert!(c.get(&format!("/posts/{}", id(&after))).is_err());
    // A second device of b opens the link from the server's signed link packet.
    let mut b2 = s.client();
    sign_in(&mut b2, &email(&s, "link_reader"), PASSWORD).unwrap();
    assert_eq!(post_body(&mut b2, &id(&after))["text"], "after the removal");

    // The server refuses a v3 grant whose link is not the author's link to that reader, or that
    // carries a signature, so nobody can pass off one reader's link for another.
    let epoch: String = s.json(&format!("SELECT to_json(id) FROM audience_epochs WHERE owner_id='{aid}' AND kind='met' ORDER BY version DESC LIMIT 1")).as_str().unwrap().to_owned();
    let packet = s.json(&format!(
        "SELECT packet FROM audience_grants WHERE epoch_id='{epoch}' AND recipient_id='{}'",
        id(&b.account)
    ));
    let mut forged = packet.clone();
    let other_link = s.json(&format!(
        "SELECT to_json(id) FROM audience_links WHERE owner_id='{aid}' AND peer_id='{}'",
        id(&c.account)
    ));
    forged["message"]["grant"]["link"] = other_link;
    fail(
        a.post_json(&format!("/audiences/{epoch}/grants"), forged),
        "unknown_audience_link",
    );
    let mut signed = packet.clone();
    signed["signature"] = json!("AAAA");
    fail(
        a.post_json(&format!("/audiences/{epoch}/grants"), signed),
        "unknown_audience_link",
    );
}
