//! End-to-end encrypted peer cards (names between people who met), declining requests, and
//! username availability (docs/specs/rate-limits.md).
mod common;
use common::*;
use serde_json::{json, Value};
use socialhub_client_core::{crypto, encoded};

fn guest(s: &System) -> Sdk {
    let mut c = s.client();
    c.prepare_anonymous(PASSWORD).unwrap();
    c.register_anonymous("cli").unwrap();
    c
}

fn scan(scanner: &mut Sdk, issuer: &mut Sdk) -> String {
    let code = issuer.connection_code().unwrap();
    id(&scanner
        .scan_connection_code(code["token"].as_str().unwrap())
        .unwrap())
}

/// A card from `from` to `to` built by hand, so tests can choose the version.
fn card(from: &Sdk, to: &Sdk, name: &str, version: u64) -> Value {
    let (me, peer) = (from.account["id"].clone(), to.account["id"].clone());
    let context = json!({"purpose":"peer-card","from":me,"to":peer});
    let plain = json!({"v":1,"username":name,"version":version});
    let grant = crypto(
        json!({"public_key":to.account["receiving_public_key"],"key":encoded(serde_json::to_vec(&plain).unwrap()),"context":context}),
        "grant_wrap",
    )
    .unwrap();
    from.packet(
        json!({"v":1,"purpose":"peer-card","from":me,"to":peer,"version":version,"grant":grant}),
        false,
    )
    .unwrap()
}

/// PUT a card to the peer it is addressed to (packet first, so it can borrow the sender).
fn put_card(packet: Value, from: &mut Sdk) -> anyhow::Result<Value> {
    let to = field(&packet["message"], "to");
    put(from, &format!("/connections/cards/{to}"), packet)
}

#[test]
fn guests_and_accounts_exchange_names_end_to_end_after_a_qr_scan() {
    let s = System::configured(|settings| settings.anonymous_pow_bits = 0);
    let mut ari = guest(&s);
    let mut bo = guest(&s);
    ari.set_profile_username("ari_local").unwrap();
    bo.set_profile_username("bo_local").unwrap();
    assert_eq!(ari.profile(), json!({"username":"ari_local"}));
    fail(ari.set_profile_username("Not Valid"), "invalid_username");

    // Pending: the scanner's card already reaches the person deciding on the request.
    let request = scan(&mut ari, &mut bo);
    let names = ari.sync_peer_cards().unwrap();
    assert_eq!(names, json!({"names":{}}));
    let names = bo.sync_peer_cards().unwrap();
    assert_eq!(names["names"][id(&ari.account)], "ari_local");
    bo.accept_connection(&request).unwrap();
    assert_eq!(
        ari.sync_peer_cards().unwrap()["names"][id(&bo.account)],
        "bo_local"
    );
    // A rename travels with a higher version; an unchanged profile sends nothing new.
    bo.set_profile_username("bo_renamed").unwrap();
    bo.sync_peer_cards().unwrap();
    let before = bo.transport.seen.len();
    bo.sync_peer_cards().unwrap();
    assert!(!bo.transport.seen[before..]
        .iter()
        .any(|p| p.starts_with("/connections/cards/")));
    assert_eq!(
        ari.sync_peer_cards().unwrap()["names"][id(&bo.account)],
        "bo_renamed"
    );

    // Guest and account: the account's card carries its username automatically.
    let mut cleo = s.user("cleo_account", false);
    assert_eq!(cleo.profile()["username"], "cleo_account");
    let request = scan(&mut ari, &mut cleo);
    ari.sync_peer_cards().unwrap(); // what the web app does right after a scan
    cleo.accept_connection(&request).unwrap();
    assert_eq!(
        cleo.sync_peer_cards().unwrap()["names"][id(&ari.account)],
        "ari_local"
    );
    assert_eq!(
        ari.sync_peer_cards().unwrap()["names"][id(&cleo.account)],
        "cleo_account"
    );
    // The server stores sealed cards only.
    assert_eq!(
        s.count(
            "SELECT count(*) FROM peer_cards WHERE strpos(packet::text,'ari_local')>0 OR strpos(packet::text,'bo_renamed')>0"
        ),
        0
    );
    assert!(s.count("SELECT count(*) FROM peer_cards") >= 4);

    // Upgrading a guest makes the account username the name peers see.
    let address = email(&s, "ari");
    let (verification, code) = email_code(&mut ari, &address);
    ari.upgrade_anonymous(&address, "ari_account", &verification, &code)
        .unwrap();
    assert_eq!(ari.profile()["username"], "ari_account");
    ari.sync_peer_cards().unwrap();
    assert_eq!(
        bo.sync_peer_cards().unwrap()["names"][id(&ari.account)],
        "ari_account"
    );
}

#[test]
fn peer_cards_require_a_relationship_a_signature_and_a_growing_version() {
    let s = System::configured(|settings| settings.anonymous_pow_bits = 0);
    let mut a = guest(&s);
    let mut b = guest(&s);
    let mut stranger = guest(&s);
    fail(
        put_card(card(&stranger, &a, "stranger", 1), &mut stranger),
        "403: card_not_allowed",
    );
    let request = scan(&mut a, &mut b);
    // Pending, in both directions.
    put_card(card(&a, &b, "a_name", 5), &mut a).unwrap();
    put_card(card(&b, &a, "b_name", 1), &mut b).unwrap();
    // The same packet again is idempotent; an older or different one at the same version is not.
    let same = card(&a, &b, "a_name", 6);
    put_card(same.clone(), &mut a).unwrap();
    put_card(same, &mut a).unwrap();
    fail(
        put_card(card(&a, &b, "a_old", 4), &mut a),
        "409: card_version_regression",
    );
    fail(
        put_card(card(&a, &b, "a_other", 6), &mut a),
        "409: card_version_regression",
    );
    // Forged signature, wrong addressing and oversize cards are refused.
    let mut forged = card(&a, &b, "a_name", 7);
    forged["signature"] = card(&stranger, &b, "x", 7)["signature"].clone();
    fail(put_card(forged, &mut a), "403: invalid_signature");
    fail(
        put_card(card(&a, &b, "a_name", 8), &mut stranger),
        "422: invalid_card",
    );
    let mut large = card(&a, &b, &"a".repeat(40), 9);
    large["message"]["grant"]["ciphertext"] = json!(encoded(vec![0u8; 5000]));
    fail(put_card(large, &mut a), "413: card_too_large");
    b.accept_connection(&request).unwrap();
    put_card(card(&a, &b, "a_connected", 10), &mut a).unwrap();
    assert_eq!(
        b.sync_peer_cards().unwrap()["names"][id(&a.account)],
        "a_connected"
    );
    let cards = stranger.get("/connections/cards").unwrap();
    assert_eq!(cards, json!({"cards":[]}));
}

#[test]
fn recipients_decline_pending_requests_idempotently() {
    let s = System::configured(|settings| settings.anonymous_pow_bits = 0);
    let mut g = guest(&s);
    let mut a = s.user("decliner", false);
    g.set_profile_username("hopeful").unwrap();
    let request = scan(&mut g, &mut a);
    g.sync_peer_cards().unwrap();
    fail(g.decline_connection(&request), "404");
    assert_eq!(
        a.decline_connection(&request).unwrap(),
        json!({"id":request,"state":"declined"})
    );
    a.decline_connection(&request).unwrap();
    let rows = g.get("/connections/requests").unwrap();
    assert_eq!(rows["requests"][0]["state"], "declined");
    let message = json!({"v":1,"purpose":"met-accept","request_id":request,"sender_id":g.account["id"],
        "recipient_id":a.account["id"],"request_digest":socialhub_client_core::digest(&rows["requests"][0]["request"]).unwrap()});
    let acceptance = a.packet(message, false).unwrap();
    fail(
        a.post_json(&format!("/connections/{request}/accept"), acceptance),
        "409: not_pending",
    );
    // Declined people no longer exchange cards, and a new scan is possible.
    assert_eq!(a.sync_peer_cards().unwrap(), json!({"names":{}}));
    fail(
        put_card(card(&g, &a, "hopeful", u64::MAX >> 12), &mut g),
        "403: card_not_allowed",
    );
    // (A later code slot: the same slot would return the declined request again.)
    s.sql("UPDATE connection_requests SET code_expires_at=code_expires_at-100; DELETE FROM connection_codes");
    let again = scan(&mut g, &mut a);
    a.accept_connection(&again).unwrap();
}

#[test]
fn usernames_report_availability_with_suggestions_and_conflicts_are_named() {
    let s = System::configured(|settings| settings.anonymous_pow_bits = 0);
    s.user("taken_name", false);
    s.user("taken_name_2", false);
    let mut c = s.client();
    assert_eq!(
        c.username_check("taken_name").unwrap(),
        json!({"valid":true,"available":false,"suggestions":["taken_name_3","taken_name_4","taken_name_5"]})
    );
    assert_eq!(
        c.username_check("free_name").unwrap(),
        json!({"valid":true,"available":true,"suggestions":[]})
    );
    assert_eq!(
        c.username_check("No").unwrap(),
        json!({"valid":false,"available":false,"suggestions":[]})
    );
    let long = "l".repeat(40);
    s.user(&long, false);
    let suggestions = c.username_check(&long).unwrap()["suggestions"].clone();
    for name in suggestions.as_array().unwrap() {
        let name = name.as_str().unwrap();
        assert!(name.len() <= 40 && socialhub_client_core::peer_cards::valid_username(name));
    }
    assert_eq!(suggestions.as_array().unwrap().len(), 3);

    let address = email(&s, "second");
    let (verification, code) = email_code(&mut c, &address);
    fail(
        c.signup(&address, "taken_name", PASSWORD, &verification, &code),
        "409: username_taken",
    );
    let mut g = guest(&s);
    let address = email(&s, "guest_upgrade");
    let (verification, code) = email_code(&mut g, &address);
    fail(
        g.upgrade_anonymous(&address, "taken_name_2", &verification, &code),
        "409: username_taken",
    );
    g.upgrade_anonymous(&address, "fresh_upgrade", &verification, &code)
        .unwrap();
    // The email case keeps its own code.
    let mut d = s.client();
    let (verification, code) = email_code(&mut d, &email(&s, "taken_name"));
    fail(
        d.signup(
            &email(&s, "taken_name"),
            "another_name",
            PASSWORD,
            &verification,
            &code,
        ),
        "409: account_conflict",
    );
}
