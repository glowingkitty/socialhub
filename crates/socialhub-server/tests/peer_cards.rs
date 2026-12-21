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
    assert_eq!(
        names,
        json!({"names":{},"mutuals":{},"connection_revision":0})
    );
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
    large["message"]["grant"]["ciphertext"] = json!(encoded(vec![0u8; 15000]));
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
    let pending = g.get("/connections/requests").unwrap();
    fail(g.decline_connection(&request), "404");
    assert_eq!(
        a.decline_connection(&request).unwrap(),
        json!({"id":request,"state":"declined"})
    );
    a.decline_connection(&request).unwrap();
    // A declined request is deleted at once (data minimisation): nobody sees it any more.
    let rows = g.get("/connections/requests").unwrap();
    assert_eq!(rows["requests"], json!([]));
    let message = json!({"v":1,"purpose":"met-accept","request_id":request,"sender_id":g.account["id"],
        "recipient_id":a.account["id"],"request_digest":socialhub_client_core::digest(&pending["requests"][0]["request"]).unwrap()});
    let acceptance = a.packet(message, false).unwrap();
    fail(
        a.post_json(&format!("/connections/{request}/accept"), acceptance),
        "404",
    );
    // Declined people no longer exchange cards, and a new scan is possible.
    assert_eq!(
        a.sync_peer_cards().unwrap(),
        json!({"names":{},"mutuals":{},"connection_revision":0})
    );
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

/// Open the card `from` → `to` stored on the server with the recipient's receiving key.
fn stored_plaintext(s: &System, from: &Sdk, to: &Sdk) -> Value {
    let (f, t) = (id(&from.account), id(&to.account));
    let packet: Value = s
        .runtime
        .block_on(
            sqlx::query_scalar("SELECT packet FROM peer_cards WHERE owner_id=$1 AND peer_id=$2")
                .bind(&f)
                .bind(&t)
                .fetch_one(&s.state.pool),
        )
        .unwrap();
    // Cards to a peer with a PQ identity are hybrid (v2) grants, opened with the X-Wing key.
    let opened = to
        .open_grant(
            &packet["message"]["grant"],
            &json!({"purpose":"peer-card","from":f,"to":t}),
        )
        .unwrap();
    socialhub_client_core::decode_json(&opened).unwrap()
}

fn connect_pair(a: &mut Sdk, b: &mut Sdk) {
    let request = scan(a, b);
    b.accept_connection(&request).unwrap();
}

#[test]
fn mutual_connections_are_the_intersection_of_active_connections_only() {
    let s = System::configured(|settings| settings.anonymous_pow_bits = 0);
    let mut a = s.user("mutual_a", false);
    let mut b = s.user("mutual_b", false);
    let mut c = s.user("mutual_c", false);
    let mut d = s.user("mutual_d", false);
    let mut e = guest(&s);
    e.set_profile_username("pending_e").unwrap();
    let (ia, ib, ic, id_) = (
        id(&a.account),
        id(&b.account),
        id(&c.account),
        id(&d.account),
    );
    connect_pair(&mut a, &mut b);
    connect_pair(&mut a, &mut c);
    connect_pair(&mut d, &mut a);
    scan(&mut a, &mut e); // stays a pending request
    a.set_close(&ic, true, false).unwrap(); // close and met count alike
    for x in [&mut a, &mut b, &mut c, &mut d, &mut e] {
        x.sync_peer_cards().unwrap();
    }
    // B and C connect later: both republish with fresh hints (the connection set changed).
    s.sql("DELETE FROM connection_codes"); // each issuer's code is single use
    connect_pair(&mut b, &mut c);
    for _ in 0..2 {
        for x in [&mut a, &mut b, &mut c, &mut d, &mut e] {
            x.sync_peer_cards().unwrap();
        }
    }
    let synced = a.sync_peer_cards().unwrap();
    assert_eq!(synced["names"][&ib], "mutual_b");
    assert_eq!(
        synced["mutuals"],
        json!({ib.clone():[ic.clone()], ic.clone():[ib.clone()], id_.clone():[]})
    );
    assert_eq!(a.mutual_connections(), synced["mutuals"]);
    assert_eq!(
        b.sync_peer_cards().unwrap()["mutuals"],
        json!({ia.clone():[ic.clone()], ic.clone():[ia.clone()]})
    );
    assert_eq!(
        c.sync_peer_cards().unwrap()["mutuals"],
        json!({ia.clone():[ib.clone()], ib.clone():[ia.clone()]})
    );
    assert_eq!(
        d.sync_peer_cards().unwrap()["mutuals"],
        json!({ia.clone():[]})
    );

    // The pending peer gets a name but no hints; an active peer gets a padded, sorted list.
    let pending = stored_plaintext(&s, &a, &e);
    assert_eq!(pending["username"], "mutual_a");
    assert!(pending.get("mutual").is_none(), "{pending}");
    assert!(e.state["peer_mutuals"][&ia].is_null());
    assert_eq!(e.sync_peer_cards().unwrap()["mutuals"], json!({}));
    let to_b = stored_plaintext(&s, &a, &b);
    let hints = to_b["mutual"]["hints"].as_array().unwrap();
    assert_eq!(hints.len(), 32);
    assert!(hints.windows(2).all(|w| w[0].as_str() < w[1].as_str()));
    for plain in [&pending, &to_b, &stored_plaintext(&s, &a, &c)] {
        assert!(!plain.to_string().contains("close"), "{plain}");
    }
    // The server only stores sealed packets: no name, no hints, no close status.
    assert_eq!(
        s.count(
            "SELECT count(*) FROM peer_cards WHERE strpos(packet::text,'mutual')>0 OR strpos(packet::text,'hints')>0 OR strpos(packet::text,'close')>0"
        ),
        0
    );
}

#[test]
fn a_card_with_the_largest_hint_list_fits_the_size_limit() {
    let s = System::configured(|settings| settings.anonymous_pow_bits = 0);
    let mut a = guest(&s);
    let mut b = guest(&s);
    scan(&mut a, &mut b);
    let (me, peer) = (a.account["id"].clone(), b.account["id"].clone());
    let ids: Vec<String> = (0..1000).map(|i| format!("{i:032x}")).collect();
    let mut n = 0u8;
    let hints = socialhub_client_core::peer_cards::mutual_hints(
        &[0; 16],
        ids.iter().map(String::as_str),
        || {
            n = n.wrapping_add(1);
            [n; 8]
        },
    );
    assert_eq!(
        hints.len(),
        socialhub_client_core::peer_cards::MAX_MUTUAL_HINTS
    );
    let plain = json!({"v":1,"username":"x".repeat(40),"version":u64::MAX >> 12,
        "mutual":{"salt":encoded([0u8; 16]),"hints":hints}});
    let grant = crypto(
        json!({"public_key":b.account["receiving_public_key"],"key":encoded(serde_json::to_vec(&plain).unwrap()),
            "context":{"purpose":"peer-card","from":me,"to":peer}}),
        "grant_wrap",
    )
    .unwrap();
    let packet = a
        .packet(
            json!({"v":1,"purpose":"peer-card","from":me,"to":peer,"version":u64::MAX >> 12,"grant":grant}),
            false,
        )
        .unwrap();
    let size = socialhub_client_core::canonical(&packet).unwrap().len();
    // Full hints leave room under the 12 KiB limit for the private profile image keys.
    assert!(size <= 8192 && size > 4096, "{size}");
    put_card(packet, &mut a).unwrap();
}
