//! A met connection made by QR scan (Marco, 6 Dec 2026): the scanner and the code owner must each
//! end up with the other's full private side: private name, private profile key, About me fields
//! for met people, and the met audience key (so met posts open), in both directions and for
//! guests and accounts alike. Uses the exact ops the iOS app sends (`connection_preview`, then
//! `connection_redeem`, which the server accepts at once).
mod common;
use common::*;
use serde_json::{json, Value};
use socialhub_apple_core::AppleCore;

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

/// A name-only guest, as the app starts one (private name, then online).
fn guest(s: &System, name: &str) -> AppleCore {
    let mut core = AppleCore::new(&s.base).unwrap();
    ok(&mut core, "guest_start", json!({"name":name}));
    ok(&mut core, "guest_connect", json!({}));
    core
}

/// An account that began as a guest and signed up in place (like Marco's).
fn upgraded(s: &System, name: &str, username: &str) -> AppleCore {
    let mut core = guest(s, name);
    let address = email(s, username);
    ok(&mut core, "signup_prepare", json!({"password":PASSWORD}));
    let sent = ok(&mut core, "email_code", json!({"email":address}));
    let id = sent["verification_id"].as_str().unwrap().to_owned();
    let code = mailbox_code(&id);
    ok(
        &mut core,
        "signup",
        json!({"email":address,"username":username,"password":PASSWORD,"verification_id":id,"code":code}),
    );
    core
}

/// An account signed up directly.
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

/// The scanner scans the owner's code exactly like the app: preview (with the QR key), then
/// redeem. Returns what the preview decrypted.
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

/// What `viewer` knows about `peer` after its normal sync: the connections row (private name),
/// the private profile (about fields) and the peer's posts it can open.
fn view(viewer: &mut AppleCore, peer: &str) -> (Value, Value, Vec<String>) {
    ok(viewer, "peer_cards_sync", json!({}));
    let rows = ok(viewer, "connections", json!({}));
    let row = rows
        .as_array()
        .unwrap()
        .iter()
        .find(|r| r["peer"]["id"] == peer)
        .unwrap_or_else(|| panic!("no connection row for {peer}: {rows}"))
        .clone();
    let profile = viewer
        .call("private_profile_refresh", &json!({"peer_id":peer}), None)
        .unwrap_or_else(|e| json!({"error":format!("{e:#}")}));
    let page = viewer
        .call("author_page", &json!({"id":peer}), None)
        .unwrap_or_else(|_| json!({"posts":[]}));
    let texts = page["posts"]
        .as_array()
        .or_else(|| page.as_array())
        .into_iter()
        .flatten()
        .filter_map(|p| {
            p["text"]
                .as_str()
                .filter(|_| p["body_access"] == "available")
                .map(str::to_owned)
        })
        .collect();
    (row, profile, texts)
}

fn system() -> System {
    System::configured(|s| {
        s.anonymous_pow_bits = 0;
        s.moderation.provider = "mock".into();
        s.moderation.admin_email = Some("admin@example.test".into());
        s.ai_detection.provider = "mock".into();
        s.csam.hash_providers = vec!["mock".into()];
        s.csam.classifier = "mock".into();
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
    })
}

fn jpeg(w: u32, h: u32, bg: [u8; 3], fg: [u8; 3]) -> Vec<u8> {
    let img = image::RgbImage::from_fn(w, h, |x, y| {
        image::Rgb(
            if x > w / 4 && x < 3 * w / 4 && y > h / 4 && y < 3 * h / 4 {
                fg
            } else {
                bg
            },
        )
    });
    let mut out = std::io::Cursor::new(Vec::new());
    image::DynamicImage::ImageRgb8(img)
        .write_to(&mut out, image::ImageFormat::Jpeg)
        .unwrap();
    out.into_inner()
}
const SKIN: [u8; 3] = [224, 172, 105]; // the mock's "face" marker
const FIELD: [u8; 3] = [60, 140, 60];

/// A private picture (a face for the mock check) and a private background; returns the bytes the
/// other side must decrypt: (small picture, background card).
fn private_media(core: &mut AppleCore, tint: u8) -> (Vec<u8>, Vec<u8>) {
    let bg = [tint, 150, 210];
    let small = jpeg(213, 160, bg, SKIN);
    let medium = jpeg(1365, 1024, bg, SKIN);
    let large = jpeg(2048, 1536, bg, SKIN);
    core.call(
        "private_profile_image_set_checked",
        &json!({"small":socialhub_client_core::encoded(&small),"medium":socialhub_client_core::encoded(&medium)}),
        Some(&large),
    )
    .unwrap_or_else(|e| panic!("private_profile_image_set_checked: {e:#}"));
    let (card, header) = (jpeg(640, 400, bg, FIELD), jpeg(1600, 1000, bg, FIELD));
    core.call(
        "private_profile_background_set_checked",
        &json!({"card":socialhub_client_core::encoded(&card),
            "crop":{"header":{"x":500,"y":300,"zoom":100},"card":{"x":200,"y":500,"zoom":150}}}),
        Some(&header),
    )
    .unwrap_or_else(|e| panic!("private_profile_background_set_checked: {e:#}"));
    // What the server keeps is the cleaned image (metadata stripped), so compare decoded pixels.
    (small, card)
}

/// `viewer` decrypts `owner`'s private picture and background (pixels match what was set).
fn sees_private_media(viewer: &mut AppleCore, owner: &str, media: &(Vec<u8>, Vec<u8>), who: &str) {
    let same = |a: &[u8], b: &[u8]| {
        let (a, b) = (
            image::load_from_memory(a).unwrap().to_rgb8(),
            image::load_from_memory(b).unwrap().to_rgb8(),
        );
        let corner = |i: &image::RgbImage| i.get_pixel(2, 2).0;
        a.dimensions() == b.dimensions()
            && corner(&a)
                .iter()
                .zip(corner(&b))
                .all(|(x, y)| x.abs_diff(y) < 12)
    };
    let picture = viewer
        .profile_image(owner, "private", "small")
        .unwrap_or_else(|e| panic!("{who}: private picture of {owner}: {e:#}"));
    assert!(
        same(&picture, &media.0),
        "{who}: the private picture decrypts"
    );
    let background = viewer
        .profile_background(owner, "private", "card")
        .unwrap_or_else(|e| panic!("{who}: private background of {owner}: {e:#}"));
    assert!(
        same(&background, &media.1),
        "{who}: the private background decrypts"
    );
}

fn about(name: &str) -> Value {
    json!({"name":name,"note":format!("{name} likes long walks"),
        "accounts":[{"platform":"signal","kind":"username","raw":"@example.42","handle":"example.42"}]})
}

fn check_both_sides(
    a: &mut AppleCore,
    a_name: &str,
    a_post: Option<&str>,
    b: &mut AppleCore,
    b_name: &str,
    b_post: Option<&str>,
) {
    let (a_id, b_id) = (device_id(a), device_id(b));
    // Both apps poll `peer_cards_sync` every few seconds; one round each, the owner first.
    ok(a, "peer_cards_sync", json!({}));
    let (row, profile, posts) = view(b, &a_id);
    assert_eq!(row["peer"]["private_name"], a_name, "{b_name} sees {row}");
    assert_eq!(profile["shared"]["name"], a_name, "{profile}");
    assert_eq!(
        profile["shared"]["note"],
        format!("{a_name} likes long walks")
    );
    assert_eq!(profile["shared"]["accounts"][0]["handle"], "example.42");
    if let Some(a_post) = a_post {
        assert!(
            posts.iter().any(|t| t == a_post),
            "{b_name} reads {a_name}'s met post: {posts:?}"
        );
    }

    let (row, profile, posts) = view(a, &b_id);
    assert_eq!(row["peer"]["private_name"], b_name, "{a_name} sees {row}");
    assert_eq!(profile["shared"]["name"], b_name, "{profile}");
    assert_eq!(
        profile["shared"]["note"],
        format!("{b_name} likes long walks")
    );
    if let Some(b_post) = b_post {
        assert!(
            posts.iter().any(|t| t == b_post),
            "{a_name} reads {b_name}'s met post: {posts:?}"
        );
    }
}

/// Marco's case: a brand-new guest scans the QR code of an account that began as a guest and
/// already has met posts. Both see each other's name and About me, and the guest reads the
/// owner's earlier met posts without the owner posting again or opening a settings screen.
#[test]
fn qr_connect_guest_scans_account_both_sides_get_the_private_profile_and_met_posts() {
    let s = system();
    let mut marco = upgraded(&s, "Marco Example", "marco_ex");
    let marco_media = private_media(&mut marco, 90);
    ok(
        &mut marco,
        "profile_shared_set",
        json!({"shared":about("Marco Example")}),
    );
    ok(
        &mut marco,
        "post",
        json!({"text":"met post before the scan","audience":"met"}),
    );

    let mut scanner = guest(&s, "Sam Scanner");
    ok(
        &mut scanner,
        "profile_shared_set",
        json!({"shared":about("Sam Scanner")}),
    );
    let preview = qr_connect(&mut scanner, &mut marco);
    // PA-4 (docs/specs/privacy-architecture.md): the QR no longer carries the profile key, so the
    // scan shows nothing private; the profile opens after both confirmed (checked below).
    assert!(preview["shared"]["name"].is_null(), "{preview}");

    // Only the owner's ordinary poll runs (no post, no settings screen): the guest scanner gets
    // a grant for every met version and reads the earlier met post as a guest.
    check_both_sides(
        &mut marco,
        "Marco Example",
        Some("met post before the scan"),
        &mut scanner,
        "Sam Scanner",
        None,
    );
    let (marco_id, scanner_id) = (device_id(&mut marco), device_id(&mut scanner));
    // The private picture and background decrypt for the guest (a guest has none of its own).
    sees_private_media(&mut scanner, &marco_id, &marco_media, "guest scanner");
    let missing = s.count(&format!(
        "SELECT count(*) FROM audience_epochs e WHERE e.owner_id='{marco_id}' AND e.kind='met'
         AND NOT EXISTS (SELECT 1 FROM audience_grants g WHERE g.epoch_id=e.id AND g.recipient_id='{scanner_id}')"
    ));
    assert_eq!(
        missing, 0,
        "every met version of Marco is granted to the scanner"
    );

    // Where we met: the scanner saves it on the contact entry linked to Marco (as the scan
    // sheet does), Marco sees it; Marco's later edit wins and updates the scanner's entry too.
    let place = json!({"name":"Example Hall","city":"Berlin","date":"2026-12-06T15:19:00Z"});
    let link = json!({"id":"profile-link","platform":"text","kind":"socialhub-profile",
        "raw":format!("acct:{marco_id}"),"label":"SocialHub profile","via":"typed"});
    let contact = ok(
        &mut scanner,
        "contact_save",
        json!({"form":{"name":"Marco Example","accounts":[link],"met":place}}),
    );
    let contact_id = contact["id"].as_str().unwrap().to_owned();
    ok(&mut marco, "peer_cards_sync", json!({}));
    let synced = ok(&mut marco, "peer_cards_sync", json!({}));
    assert_eq!(
        synced["meeting_places"][&scanner_id]["name"], "Example Hall",
        "{synced}"
    );
    let edited = json!({"name":"Example Café","city":"Berlin","date":"2026-12-06T15:19:00Z"});
    ok(
        &mut marco,
        "meeting_place_share",
        json!({"peer_id":scanner_id,"place":edited}),
    );
    let synced = ok(&mut scanner, "peer_cards_sync", json!({}));
    assert_eq!(
        synced["meeting_places"][&marco_id]["name"], "Example Café",
        "{synced}"
    );
    assert_eq!(synced["contacts_changed"], true, "{synced}");
    let entry = ok(&mut scanner, "contacts", json!({}));
    let entry = entry
        .as_array()
        .unwrap()
        .iter()
        .find(|c| c["id"] == contact_id.as_str())
        .unwrap()
        .clone();
    assert_eq!(entry["met"]["name"], "Example Café", "{entry}");
    // The older place doesn't come back on either side.
    let synced = ok(&mut marco, "peer_cards_sync", json!({}));
    assert_eq!(
        synced["meeting_places"][&scanner_id]["name"], "Example Café",
        "{synced}"
    );
    let synced = ok(&mut scanner, "peer_cards_sync", json!({}));
    assert_eq!(
        synced["meeting_places"][&marco_id]["name"], "Example Café",
        "{synced}"
    );

    // After signup the former guest still reads Marco's earlier met post and picture.
    ok(&mut scanner, "signup_prepare", json!({"password":PASSWORD}));
    let address = email(&s, "sam_scanner");
    let sent = ok(&mut scanner, "email_code", json!({"email":address}));
    let vid = sent["verification_id"].as_str().unwrap().to_owned();
    let code = mailbox_code(&vid);
    ok(
        &mut scanner,
        "signup",
        json!({"email":address,"username":"sam_scanner","password":PASSWORD,"verification_id":vid,"code":code}),
    );
    let (_, _, posts) = view(&mut scanner, &marco_id);
    assert!(
        posts.iter().any(|t| t == "met post before the scan"),
        "{posts:?}"
    );
    sees_private_media(&mut scanner, &marco_id, &marco_media, "signed-up scanner");

    // A profile change after connecting reaches the existing connection.
    ok(
        &mut scanner,
        "profile_private_name_set",
        json!({"name":"Sam S."}),
    );
    let (row, _, _) = view(&mut marco, &scanner_id);
    assert_eq!(row["peer"]["private_name"], "Sam S.");
}

/// Account → account, and the other direction of key sharing: the scanner's met posts reach the
/// code owner too.
#[test]
fn qr_connect_account_scans_account_both_sides_get_the_private_profile_and_met_posts() {
    let s = system();
    let mut owner = account(&s, "Olive Owner", "olive_owner");
    let owner_media = private_media(&mut owner, 40);
    ok(
        &mut owner,
        "profile_shared_set",
        json!({"shared":about("Olive Owner")}),
    );
    ok(
        &mut owner,
        "post",
        json!({"text":"olive met post","audience":"met"}),
    );
    let mut scanner = account(&s, "Sven Scanner", "sven_scanner");
    ok(
        &mut scanner,
        "profile_shared_set",
        json!({"shared":about("Sven Scanner")}),
    );
    ok(
        &mut scanner,
        "post",
        json!({"text":"sven met post","audience":"met"}),
    );
    let scanner_media = private_media(&mut scanner, 200);

    qr_connect(&mut scanner, &mut owner);
    check_both_sides(
        &mut owner,
        "Olive Owner",
        Some("olive met post"),
        &mut scanner,
        "Sven Scanner",
        Some("sven met post"),
    );
    let (owner_id, scanner_id) = (device_id(&mut owner), device_id(&mut scanner));
    sees_private_media(&mut scanner, &owner_id, &owner_media, "scanner");
    sees_private_media(&mut owner, &scanner_id, &scanner_media, "owner");
}

/// The share (profile) link is not "met" (docs/specs/profile-links.md): a guest who opens it and
/// starts a chat sees the public profile only, even now that guests read media and posts shared
/// with them. No private name, About me, picture, background or met post.
#[test]
fn a_guest_from_the_share_link_sees_public_data_only() {
    let s = system();
    let mut owner = upgraded(&s, "Pia Private", "pia_private");
    let media = private_media(&mut owner, 120);
    ok(
        &mut owner,
        "profile_shared_set",
        json!({"shared":about("Pia Private")}),
    );
    ok(
        &mut owner,
        "post",
        json!({"text":"met post behind the link","audience":"met"}),
    );
    ok(&mut owner, "peer_cards_sync", json!({}));
    let link = ok(&mut owner, "profile_link", json!({}));
    let owner_id = device_id(&mut owner);
    let mut visitor = guest(&s, "Vic Visitor");
    ok(
        &mut visitor,
        "profile_link_chat",
        json!({"code":link["code"],"owner_id":owner_id,"fingerprint":link["fingerprint"]}),
    );
    ok(&mut owner, "peer_cards_sync", json!({}));
    let synced = ok(&mut visitor, "peer_cards_sync", json!({}));
    assert!(
        synced["private_names"].get(&owner_id).is_none(),
        "no private name: {synced}"
    );
    assert!(!synced.to_string().contains("Pia Private"), "{synced}");
    let about = visitor
        .call(
            "private_profile_refresh",
            &json!({"peer_id":owner_id}),
            None,
        )
        .unwrap_or(Value::Null);
    assert!(
        !about.to_string().contains("long walks"),
        "no About me for people met: {about}"
    );
    assert!(visitor
        .profile_image(&owner_id, "private", "small")
        .is_err());
    assert!(visitor
        .profile_background(&owner_id, "private", "card")
        .is_err());
    let page = visitor
        .call("author_page", &json!({"id":owner_id}), None)
        .unwrap_or(json!({"posts":[]}));
    assert!(
        !page.to_string().contains("met post behind the link"),
        "no met post: {page}"
    );
    // The owner's own copy is untouched (the fixture is real).
    sees_private_media(&mut owner, "me", &media, "owner");
}

/// Marco's devices (6 Dec 2026): the account got its post-quantum identity on one device, while
/// another device kept opening its journal with the vault from before. Cards sealed to the
/// account (hybrid, v2) then failed to open there, silently, so the new connection stayed
/// "Someone …". The first card sync of an app start re-reads the bundle and opens them.
#[test]
fn a_device_with_a_vault_older_than_the_pq_identity_heals_and_opens_hybrid_cards() {
    let s = System::new();
    let mut marco = s.user("marco_stale", false);
    let mut sam = s.user("sam_new", false);
    sam.set_private_name("Sam New").unwrap();
    marco.set_private_name("Marco Stale").unwrap();
    assert!(marco.bundle["pq"].is_object() && sam.bundle["pq"].is_object());
    // This device's saved state is from before the PQ identity existed.
    marco.vault.as_object_mut().unwrap().remove("receiving_pq");
    marco.vault.as_object_mut().unwrap().remove("signing_pq");
    marco.bundle["pq"] = Value::Null;

    connect(&mut sam, &mut marco);
    sam.sync_peer_cards().unwrap();
    let grant = s.json(&format!(
        "SELECT packet->'message'->'grant'->'v' FROM peer_cards WHERE owner_id='{}' AND peer_id='{}'",
        id(&sam.account),
        id(&marco.account)
    ));
    assert_eq!(grant, json!(2), "the card to Marco is hybrid");

    marco.sync_peer_cards().unwrap();
    assert_eq!(
        marco.peer_private_names()[id(&sam.account)],
        "Sam New",
        "the stale device reopened its vault with the PQ keys"
    );
    assert!(marco.vault["receiving_pq"].is_object());
    // And Sam gets Marco's card (with the profile key) in return.
    sam.sync_peer_cards().unwrap();
    assert_eq!(sam.peer_private_names()[id(&marco.account)], "Marco Stale");
}
