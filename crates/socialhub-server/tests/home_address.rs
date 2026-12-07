//! The home address and who sees it (docs/specs/private-profile.md, "Home address and who sees
//! it"; Marco, 7 Dec 2026): never in the private profile or QR code, close friends only by
//! default or everyone met, end-to-end encrypted in peer cards of one size, synced to the
//! owner's other devices. Uses the ops the apps send.
mod common;
use common::*;
use serde_json::{json, Value};
use socialhub_apple_core::AppleCore;

const STREET: &str = "Privatestreet 9";

fn ok(core: &mut AppleCore, op: &str, args: Value) -> Value {
    core.call(op, &args, None)
        .unwrap_or_else(|e| panic!("{op}: {e:#}"))
}

fn device_id(core: &mut AppleCore) -> String {
    ok(core, "status", json!({}))["account"]["id"]
        .as_str()
        .unwrap()
        .to_owned()
}

fn account(s: &System, name: &str, username: &str) -> AppleCore {
    let mut core = AppleCore::new(&s.base).unwrap();
    let address = email(s, username);
    let sent = ok(&mut core, "email_code", json!({"email":address}));
    let id = sent["verification_id"].as_str().unwrap().to_owned();
    let code = mailbox_code(&id);
    ok(
        &mut core,
        "signup",
        json!({"email":address,"username":username,"password":PASSWORD,"verification_id":id,"code":code}),
    );
    ok(&mut core, "profile_private_name_set", json!({"name":name}));
    core
}

fn guest(s: &System, name: &str) -> AppleCore {
    let mut core = AppleCore::new(&s.base).unwrap();
    ok(&mut core, "guest_start", json!({"name":name}));
    ok(&mut core, "guest_connect", json!({}));
    core
}

/// The scanner previews the owner's QR code (opening the private profile with the QR key) and
/// redeems it. Returns the preview.
fn qr_connect(scanner: &mut AppleCore, owner: &mut AppleCore) -> Value {
    let code = ok(owner, "connection_code", json!({}));
    let token = code["token"].as_str().unwrap().to_owned();
    let preview = ok(
        scanner,
        "connection_preview",
        json!({"token":token,"key":code["profile_key"]}),
    );
    let redeemed = ok(
        scanner,
        "connection_redeem",
        json!({"ticket":preview["ticket"],"token":token,"peer":preview["peer"]}),
    );
    assert_eq!(redeemed["state"], "accepted", "{redeemed}");
    preview
}

/// The owner's devices publish, then `viewer` syncs like the app. Returns the address `viewer`
/// sees for `owner` in the connections row, after checking the card sync output and the
/// private profile refresh agree.
fn seen(owner: &mut AppleCore, viewer: &mut AppleCore, owner_id: &str) -> Value {
    ok(owner, "peer_cards_sync", json!({}));
    let synced = ok(viewer, "peer_cards_sync", json!({}));
    let rows = ok(viewer, "connections", json!({}));
    let row = rows
        .as_array()
        .unwrap()
        .iter()
        .find(|r| r["peer"]["id"] == owner_id)
        .unwrap_or_else(|| panic!("no row for {owner_id}: {rows}"))
        .clone();
    let home = row["peer"]["home_address"].clone();
    assert_eq!(synced["home_addresses"][owner_id], home, "{synced}");
    let profile = ok(
        viewer,
        "private_profile_refresh",
        json!({"peer_id":owner_id}),
    );
    assert_eq!(profile["home_address"], home, "{profile}");
    assert_eq!(
        profile["shared"]["home_address"].is_object(),
        home.is_object()
    );
    home
}

fn card_sizes(s: &System, owner_id: &str) -> Vec<i64> {
    let sizes = s.json(&format!(
        "SELECT json_agg(length(packet::text) ORDER BY peer_id) FROM peer_cards WHERE owner_id='{owner_id}'"
    ));
    sizes
        .as_array()
        .unwrap()
        .iter()
        .map(|v| v.as_i64().unwrap())
        .collect()
}

#[test]
fn the_home_address_reaches_only_the_connections_allowed_to_see_it() {
    let s = System::configured(|settings| settings.anonymous_pow_bits = 0);
    let mut ari = account(&s, "Ari", "ari_home");
    let mut bo = account(&s, "Bo", "bo_close");
    let mut cy = account(&s, "Cy", "cy_met");
    let (ari_id, bo_id) = (device_id(&mut ari), device_id(&mut bo));
    qr_connect(&mut bo, &mut ari);
    qr_connect(&mut cy, &mut ari);

    // Nothing set: close friends by default, no address.
    assert_eq!(
        ok(&mut ari, "home_address", json!({})),
        json!({"address":null,"visibility":"close_friends"})
    );
    let set = ok(
        &mut ari,
        "home_address_set",
        json!({"address":{"label":format!("{STREET}, Hometownville"),"city":"Hometownville","latitude":53.0712,"longitude":8.8121}}),
    );
    assert_eq!(set["visibility"], "close_friends");
    assert_eq!(set["address"]["label"], "Privatestreet 9, Hometownville");
    assert_eq!(set["address"]["latitude"], 53.0712);
    let profile = ok(&mut ari, "profile", json!({}));
    assert_eq!(profile["home_address"], set);
    // The record is ciphertext of one size; the private profile does not hold it.
    let record = s.json(&format!(
        "SELECT row_to_json(r) FROM encrypted_records r WHERE owner_id='{ari_id}' AND purpose='home_address'"
    ));
    assert!(!record.to_string().contains("Privatestreet"), "{record}");
    ok(
        &mut ari,
        "connection_close",
        json!({"id":bo_id,"close":true}),
    );

    // Bo (close friend) sees it; Cy (met) does not; their cards are the same size.
    assert_eq!(
        seen(&mut ari, &mut bo, &ari_id)["label"],
        "Privatestreet 9, Hometownville"
    );
    assert_eq!(seen(&mut ari, &mut cy, &ari_id), Value::Null);
    let sizes = card_sizes(&s, &ari_id);
    assert_eq!(sizes.len(), 2);
    assert_eq!(sizes[0], sizes[1], "card sizes differ: {sizes:?}");

    // Whoever scans the QR code reads the private profile with its key: no address there.
    let mut dee = guest(&s, "Dee");
    let code = ok(&mut ari, "connection_code", json!({}));
    let preview = ok(
        &mut dee,
        "connection_preview",
        json!({"token":code["token"],"key":code["profile_key"]}),
    );
    assert!(!preview.to_string().contains(STREET), "{preview}");
    let fetched = ok(
        &mut dee,
        "private_profile_fetch",
        json!({"token":code["token"],"key":code["profile_key"]}),
    );
    assert_eq!(fetched["shared"]["name"], "Ari");
    assert!(!fetched.to_string().contains(STREET), "{fetched}");

    // Everyone met: Cy gets it with the next card; back to close friends: Cy loses it.
    ok(
        &mut ari,
        "home_address_set",
        json!({"address":set["address"],"visibility":"met"}),
    );
    assert_eq!(
        seen(&mut ari, &mut cy, &ari_id)["label"],
        "Privatestreet 9, Hometownville"
    );
    ok(
        &mut ari,
        "home_address_set",
        json!({"address":set["address"],"visibility":"close_friends"}),
    );
    assert_eq!(seen(&mut ari, &mut cy, &ari_id), Value::Null);
    assert!(seen(&mut ari, &mut bo, &ari_id).is_object());

    // Demoting Bo removes it with the next card.
    ok(
        &mut ari,
        "connection_close",
        json!({"id":bo_id,"close":false}),
    );
    assert_eq!(seen(&mut ari, &mut bo, &ari_id), Value::Null);
    let sizes = card_sizes(&s, &ari_id);
    assert_eq!(sizes[0], sizes[1], "card sizes differ: {sizes:?}");

    // Ari's second device reads address and visibility from the record and can change them.
    let mut laptop = s.client();
    sign_in(&mut laptop, &email(&s, "ari_home"), PASSWORD).unwrap();
    laptop.sync_home_address().unwrap();
    let view = laptop.home_address_view();
    assert_eq!(view["visibility"], "close_friends");
    assert_eq!(view["address"]["label"], "Privatestreet 9, Hometownville");
    laptop
        .set_home_address(&view["address"], Some(&json!("met")))
        .unwrap();
    assert_eq!(ok(&mut ari, "home_address", json!({}))["visibility"], "met");

    // Clearing it removes it from every card.
    ok(
        &mut ari,
        "home_address_set",
        json!({"address":null,"visibility":"met"}),
    );
    assert_eq!(seen(&mut ari, &mut cy, &ari_id), Value::Null);
    assert_eq!(
        ok(&mut ari, "home_address", json!({})),
        json!({"address":null,"visibility":"met"})
    );
}

#[test]
fn an_address_in_an_older_private_profile_moves_to_the_record() {
    let s = System::configured(|settings| settings.anonymous_pow_bits = 0);
    let mut ari = s.user("ari_legacy", false);
    let mut scanner = s.client();
    scanner.prepare_anonymous(PASSWORD).unwrap();
    scanner.register_anonymous("cli").unwrap();
    // An app from before 7 Dec 2026 sent it with the shared fields: saved to the record now.
    let view = ari
        .set_private_profile(&json!({"name":"Ari","home_address":{"label":"Oldstreet 1"}}))
        .unwrap();
    assert!(view["shared"]["home_address"].is_object());
    assert_eq!(view["home_address"]["visibility"], "close_friends");
    // A device whose local copy still holds it (published by an older app).
    ari.state["private_profile"]["shared"]["home_address"] = json!({"label":"Oldstreet 1"});
    ari.state["home_address"] = Value::Null;
    s.sql("UPDATE encrypted_records SET deleted=true WHERE purpose='home_address'");
    ari.migrate_home_address().unwrap();
    assert!(ari.state["private_profile"]["shared"]
        .get("home_address")
        .is_none());
    let view = ari.home_address_view();
    assert_eq!(view["address"]["label"], "Oldstreet 1");
    assert_eq!(view["visibility"], "close_friends");
    let code = ari.connection_code_with_profile().unwrap();
    let fetched = scanner
        .private_profile_fetch(&field(&code, "token"), &field(&code, "profile_key"))
        .unwrap();
    assert_eq!(fetched["shared"], json!({"name":"Ari"}));
}
