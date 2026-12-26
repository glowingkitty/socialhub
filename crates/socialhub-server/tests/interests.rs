//! Interests (docs/specs/interests.md) against the real server with the mock moderation
//! provider. The rejected test tags are the mock's marker phrases; nothing graphic is used.
mod common;
use common::*;
use serde_json::{json, Value};
use socialhub_server::limits::Window;

fn system() -> System {
    System::configured(|s| {
        s.moderation.provider = "mock".into();
        s.moderation.admin_email = Some("admin@example.test".into());
        s.anonymous_pow_bits = 0;
    })
}

fn check(c: &mut Sdk, tag: &str, kind: &str) -> Value {
    c.interest_check(tag, kind).unwrap()
}

#[test]
fn custom_tags_are_checked_curated_synonyms_shortcut_and_rejects_are_friendly() {
    let s = system();
    let mut alice = s.user("alice", true);
    let me = id(&alice.account);

    let ok = check(&mut alice, "  Sourdough   baking ", "public");
    assert_eq!(ok["ok"], true);
    assert_eq!(ok["tag"], "Sourdough baking");
    let check_id = ok["check_id"].as_str().unwrap().to_owned();
    // Only the hash and outcome are kept for a passed tag.
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM interest_checks WHERE id='{check_id}' AND ok AND tag IS NULL AND length(tag_sha256)=64"
        )),
        1
    );

    // A curated label or synonym becomes that interest: no model call, nothing stored.
    let before = s.count("SELECT count(*) FROM interest_checks");
    let curated = check(&mut alice, "BOULDERING", "public");
    assert_eq!(
        curated,
        json!({"ok":true,"curated":"climbing","tag":"BOULDERING"})
    );
    assert_eq!(s.count("SELECT count(*) FROM interest_checks"), before);

    // A private reject is just rejected: no strike, no tag text kept.
    let r = check(&mut alice, "Stolen credit cards", "private");
    assert_eq!(r["ok"], false);
    assert_eq!(r["code"], "interest_tag_not_allowed");
    assert_eq!(r["category"], "illegal");
    assert_eq!(r["strike"], false);
    assert!(r["reason"]
        .as_str()
        .unwrap()
        .starts_with("This tag can't be used"));
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM strikes WHERE account_id='{me}'"
        )),
        0
    );
    assert_eq!(
        s.count("SELECT count(*) FROM interest_checks WHERE tag IS NOT NULL"),
        0
    );

    // Uncertain (the mock's "toxic" review) rejects without a strike, public or not.
    let r = check(&mut alice, "Stupid people", "public");
    assert_eq!(r["ok"], false);
    assert_eq!(r["strike"], false);
    assert_eq!(
        r["reason"],
        "We couldn't approve this tag. Try different words."
    );

    // A clear public block is a rejected attempt (owner decision, 30 Nov 2026): one gives no
    // strike, the third within 7 days gives one whose reason names that tag; the text of each
    // rejected public tag is kept for appeals.
    let r = check(&mut alice, "Stolen credit cards", "public");
    assert_eq!(r["ok"], false);
    assert_eq!(r["strike"], false);
    assert_eq!(r["strikes"]["active_strikes"], 0);
    assert_eq!(
        check(&mut alice, "Buying cocaine", "public")["strike"],
        false
    );
    let r = check(&mut alice, "Fake passports", "public");
    assert_eq!(r["strike"], true);
    assert_eq!(r["strikes"]["active_strikes"], 1);
    assert_eq!(r["strikes"]["strikes"][0]["source"], "tag");
    assert_eq!(r["strikes"]["strikes"][0]["attempts_counted"], 3);
    let strike = s.json(&format!(
        "SELECT json_build_object('post',post_id,'reason',reason) FROM strikes WHERE account_id='{me}'"
    ));
    assert!(strike["post"].is_null());
    assert!(strike["reason"]
        .as_str()
        .unwrap()
        .contains("Fake passports"));
    assert_eq!(
        s.count("SELECT count(*) FROM interest_checks WHERE kind='public' AND NOT ok AND tag='Stolen credit cards'"),
        1
    );
    let standing = alice.get("/me/moderation").unwrap();
    assert_eq!(standing["active_strikes"], 1);
    // The admin view lists it.
    let admin = s
        .runtime
        .block_on(socialhub_server::strikes::account(&s.state, &me))
        .unwrap();
    // Every rejected public tag is listed (the uncertain one too, without a strike).
    let tags: Vec<&str> = admin["rejected_interest_tags"]
        .as_array()
        .unwrap()
        .iter()
        .filter_map(|t| t["tag"].as_str())
        .collect();
    assert_eq!(
        tags,
        [
            "Stupid people",
            "Stolen credit cards",
            "Buying cocaine",
            "Fake passports"
        ]
    );

    // A threat of violence is a strike at once; the second strike pauses public posting:
    // public tags can no longer be checked, private ones can.
    let r = check(&mut alice, "I will kill you", "public");
    assert_eq!(r["strike"], true);
    assert_eq!(r["strikes"]["active_strikes"], 2);
    fail(
        alice.interest_check("Pottery", "public"),
        "public_posting_paused",
    );
    assert_eq!(check(&mut alice, "Moth spotting", "private")["ok"], true);

    // The tag rule is enforced on the server too.
    fail(
        alice.post_json(
            "/interests/check",
            json!({"tag":"<b>x</b>","kind":"private"}),
        ),
        "invalid_interest_tag",
    );
    fail(
        alice.post_json("/interests/check", json!({"tag":"Chess","kind":"secret"})),
        "invalid_interest_kind",
    );
}

#[test]
fn guests_check_private_tags_only() {
    let s = system();
    let mut guest = s.client();
    guest.prepare_anonymous(PASSWORD).unwrap();
    guest.register_anonymous("web").unwrap();
    assert_eq!(check(&mut guest, "Moth spotting", "private")["ok"], true);
    fail(
        guest.interest_check("Moth spotting", "public"),
        "account_required",
    );
    fail(
        guest.public_interests_set(&json!(["chess"]), &json!([])),
        "account_required",
    );
}

#[test]
fn checks_fail_closed_without_a_checker_and_are_rate_limited() {
    let s = System::new();
    let mut alice = s.user("alice", true);
    fail(
        alice.interest_check("Sourdough baking", "public"),
        "interest_check_unavailable",
    );
    // Curated matches need no checker.
    assert_eq!(
        check(&mut alice, "Rock climbing", "public")["curated"],
        "climbing"
    );

    let s = System::configured(|s| {
        s.moderation.provider = "mock".into();
        s.limits.account.interest_checks = Window::new(Some(2), None, None);
    });
    let mut bob = s.user("bob", true);
    check(&mut bob, "Sourdough baking", "public");
    check(&mut bob, "Moth spotting", "private");
    fail(
        bob.interest_check("Kite surfing at dawn", "public"),
        "interest_check_rate_limited",
    );
    // Curated matches are not counted.
    assert_eq!(
        check(&mut bob, "bouldering", "public")["curated"],
        "climbing"
    );
}

#[test]
fn public_interests_need_valid_checks_and_show_on_the_public_profile() {
    let s = system();
    let mut alice = s.user("alice", true);
    let mut bob = s.user("bob", true);
    let me = id(&alice.account);

    let ok = check(&mut alice, "Sourdough baking", "public");
    let check_id = ok["check_id"].clone();
    let r = alice
        .public_interests_set(
            &json!(["climbing", "chess"]),
            &json!([{"tag":"Sourdough baking","check_id":check_id}]),
        )
        .unwrap();
    assert_eq!(
        r["interests"],
        json!({"ids":["climbing","chess"],"custom":["Sourdough baking"]})
    );
    // Another account sees them on the public profile.
    let person = bob.get(&format!("/people/{me}")).unwrap();
    assert_eq!(person["interests"], r["interests"]);
    // Connections (cached by revision) pick up a change of a peer's interests.
    connect(&mut alice, &mut bob);
    let peer_interests = |bob: &mut Sdk| {
        bob.connections_synced()
            .unwrap()
            .into_iter()
            .find(|c| c["peer"]["id"] == me.as_str())
            .unwrap()["peer"]["interests"]
            .clone()
    };
    assert_eq!(peer_interests(&mut bob), r["interests"]);
    alice
        .public_interests_set(&json!(["hiking"]), &json!([]))
        .unwrap();
    assert_eq!(
        peer_interests(&mut bob),
        json!({"ids":["hiking"],"custom":[]})
    );
    let r = alice
        .public_interests_set(
            &json!(["climbing", "chess"]),
            &json!([{"tag":"Sourdough baking","check_id":check_id}]),
        )
        .unwrap();
    assert_eq!(peer_interests(&mut bob), r["interests"]);
    assert_eq!(
        alice.get("/me").unwrap()["account"]["interests"],
        r["interests"]
    );
    // Other public-profile fields are kept.
    s.sql(&format!(
        "UPDATE accounts SET public_profile=(public_profile::jsonb || '{{\"city\":\"Berlin\",\"guest_visible\":true}}')::json, profile_status='validated' WHERE id='{me}'"
    ));
    let preview = s.client().get("/public/preview").unwrap();
    let listed = preview["people"]
        .as_array()
        .unwrap()
        .iter()
        .find(|p| p["id"] == me.as_str())
        .cloned()
        .unwrap();
    assert_eq!(listed["interests"], r["interests"]);

    // A stored tag stays without a new check; a new one needs a passed public check of the
    // same account and tag within the hour.
    alice
        .public_interests_set(&json!(["chess"]), &json!([{"tag":"Sourdough baking"}]))
        .unwrap();
    assert_eq!(
        s.json(&format!(
            "SELECT public_profile::jsonb->'city' FROM accounts WHERE id='{me}'"
        )),
        json!("Berlin")
    );
    fail(
        alice.public_interests_set(&json!([]), &json!([{"tag":"Moth spotting"}])),
        "interest_check_required",
    );
    let private = check(&mut alice, "Moth spotting", "private");
    fail(
        alice.public_interests_set(
            &json!([]),
            &json!([{"tag":"Moth spotting","check_id":private["check_id"]}]),
        ),
        "interest_check_required",
    );
    let bobs = check(&mut bob, "Moth spotting", "public");
    fail(
        alice.public_interests_set(
            &json!([]),
            &json!([{"tag":"Moth spotting","check_id":bobs["check_id"]}]),
        ),
        "interest_check_required",
    );
    fail(
        alice.public_interests_set(
            &json!([]),
            &json!([{"tag":"Different words","check_id":check_id}]),
        ),
        "interest_check_required",
    );
    let fresh = check(&mut alice, "Moth spotting", "public");
    s.sql(&format!(
        "UPDATE interest_checks SET created_at=now()-interval '61 minutes' WHERE id='{}'",
        fresh["check_id"].as_str().unwrap()
    ));
    fail(
        alice.public_interests_set(
            &json!([]),
            &json!([{"tag":"Moth spotting","check_id":fresh["check_id"]}]),
        ),
        "interest_check_required",
    );

    // Unknown ids, too many ids or tags.
    fail(
        alice.public_interests_set(&json!(["not_a_real_interest"]), &json!([])),
        "invalid_interest",
    );
    fail(
        alice.public_interests_set(&json!(["chess", "chess"]), &json!([])),
        "invalid_interest",
    );
    let catalog: Value = serde_json::from_str(include_str!(
        "../../../frontend/src/lib/interests/catalog.json"
    ))
    .unwrap();
    let ids: Vec<Value> = catalog["interests"]
        .as_array()
        .unwrap()
        .iter()
        .filter(|i| i["retired"] != true)
        .take(31)
        .map(|i| i["id"].clone())
        .collect();
    fail(
        alice.public_interests_set(&json!(ids), &json!([])),
        "too_many_interests",
    );
    let thirty = &ids[..30];
    assert_eq!(
        alice
            .public_interests_set(&json!(thirty), &json!([]))
            .unwrap()["interests"]["ids"]
            .as_array()
            .unwrap()
            .len(),
        30
    );
    let six: Vec<Value> = (0..6)
        .map(|i| json!({"tag":format!("Tag number {i}")}))
        .collect();
    fail(
        alice.public_interests_set(&json!([]), &json!(six)),
        "too_many_interests",
    );
    // A tag that is a curated synonym is stored as that interest.
    let r = alice
        .public_interests_set(&json!([]), &json!([{"tag":"Bouldering"}]))
        .unwrap();
    assert_eq!(r["interests"], json!({"ids":["climbing"],"custom":[]}));

    // Clearing removes the key: nothing is shown.
    alice.public_interests_set(&json!([]), &json!([])).unwrap();
    assert!(bob.get(&format!("/people/{me}")).unwrap()["interests"].is_null());
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM accounts WHERE id='{me}' AND public_profile::jsonb ? 'interests'"
        )),
        0
    );
}

#[test]
fn filter_profile_keeps_birth_year_and_private_languages_off_the_public_profile() {
    let s = system();
    let mut alice = s.user("alice", true);
    let mut bob = s.user("bob", true);
    let owner = id(&alice.account);
    alice
        .set_public_profile(json!({"filter_profile":{"languages":["English"]}}))
        .unwrap();
    assert!(alice
        .set_public_profile(json!({"filter_profile":{"birthYear":1997}}))
        .is_err());

    let saved = alice
        .set_private_filter_field("languages", &json!(["Finnish"]))
        .unwrap();
    assert_eq!(
        saved["shared"]["filter_profile"]["languages"],
        json!(["Finnish"])
    );
    alice
        .set_private_filter_field("birthYear", &json!(1997))
        .unwrap();
    let public = bob.directory_person(&owner).unwrap();
    assert_eq!(public["filter_profile"], json!({"languages":["English"]}));
    assert!(bob.private_profile_refresh(&owner).is_err());
    let packet = s.json("SELECT packet FROM private_profiles").to_string();
    assert!(!packet.contains("Finnish") && !packet.contains("birthYear"));

    // Updating or clearing one private field preserves the others.
    alice
        .set_private_filter_field("languages", &Value::Null)
        .unwrap();
    assert_eq!(
        alice.private_profile_view()["shared"]["filter_profile"],
        json!({"birthYear":1997})
    );
}

#[test]
fn private_interests_stay_inside_the_encrypted_private_profile() {
    let s = system();
    let mut alice = s.user("alice", false);
    // Checked first (private: nothing but the hash is kept), then sealed on the device.
    assert_eq!(
        check(&mut alice, "Secret moth collecting", "private")["ok"],
        true
    );
    let view = alice
        .set_private_profile(&json!({"name":"Alice","interests":{"ids":["chess"],"custom":["Secret moth collecting"]}}))
        .unwrap();
    assert_eq!(
        view["shared"]["interests"],
        json!({"ids":["chess"],"custom":["Secret moth collecting"]})
    );
    let packet = s.json("SELECT packet FROM private_profiles").to_string();
    assert!(!packet.contains("moth") && !packet.contains("chess"));
    assert_eq!(
        s.count("SELECT count(*) FROM interest_checks WHERE tag IS NOT NULL"),
        0
    );
    assert_eq!(
        s.count("SELECT count(*) FROM accounts WHERE public_profile::text LIKE '%moth%'"),
        0
    );
    // Every text column of every table in the test schema: no plaintext tag anywhere.
    let columns = s.json(&format!(
        "SELECT coalesce(json_agg(json_build_array(table_name, column_name)),'[]'::json) FROM information_schema.columns WHERE table_schema='{}' AND data_type IN ('text','character varying','json','jsonb','ARRAY')",
        s.schema
    ));
    let mut found = 0;
    for c in columns.as_array().unwrap() {
        let (table, column) = (c[0].as_str().unwrap(), c[1].as_str().unwrap());
        found += s.count(&format!(
            "SELECT count(*) FROM \"{table}\" WHERE \"{column}\"::text ILIKE '%moth collecting%'"
        ));
    }
    assert_eq!(found, 0, "a private tag reached a server table");
    // Invalid private interests are refused on the device.
    assert!(alice
        .set_private_profile(&json!({"interests":{"ids":["Not valid"]}}))
        .is_err());
}

#[test]
fn private_interests_are_set_alone_and_an_unread_profile_says_so() {
    let s = system();
    let mut alice = s.user("alice", false);
    assert_eq!(
        alice.private_profile_view()["shared_loaded"],
        false,
        "never read: unknown, not empty"
    );
    alice.sync_private_profile(true).unwrap();
    assert_eq!(
        alice.private_profile_view()["shared_loaded"],
        true,
        "the server has none"
    );
    alice
        .set_private_profile(&json!({"name":"Alice","note":"Moths","interests":{"ids":["chess"]}}))
        .unwrap();
    let view = alice
        .set_private_interests(&json!({"ids":["yoga"],"custom":["Night swimming"]}))
        .unwrap();
    assert_eq!(view["shared_loaded"], true);
    assert_eq!(
        view["shared"]["interests"],
        json!({"ids":["yoga"],"custom":["Night swimming"]})
    );
    assert_eq!(view["shared"]["name"], "Alice");
    assert_eq!(view["shared"]["note"], "Moths");
    assert!(alice
        .set_private_interests(&json!({"ids":["Not valid"]}))
        .is_err());
    let view = alice.set_private_interests(&Value::Null).unwrap();
    assert!(view["shared"]["interests"].is_null());
    assert_eq!(view["shared"]["name"], "Alice");
}

#[test]
fn events_and_spaces_carry_curated_interests() {
    let s = system();
    s.seed_space();
    let mut alice = s.user("alice", true);
    // Events (docs/specs/events-projects.md) keep their curated ids in the plain index.
    let when = (chrono::Utc::now() + chrono::Duration::days(5)).format("%Y-%m-%d");
    let event = |tags: Value| json!({"title":"Bouldering meetup","text":"Bring shoes.","starts_at":format!("{when}T10:00:00+01:00"),"ends_at":format!("{when}T12:00:00+01:00"),"timezone":"Europe/Berlin","place":{"space_id":SPACE,"address":"Tempelhofer Feld, Berlin","lat_e6":52_473_000,"lon_e6":13_401_000},"interests":tags});
    let created = alice
        .item_write(
            "event",
            event(json!(["climbing", "hiking"])),
            "public",
            &[],
            None,
        )
        .unwrap();
    let id = created["id"].as_str().unwrap().to_owned();
    let listed = alice.events_list(None).unwrap();
    let found = listed
        .as_array()
        .unwrap()
        .iter()
        .find(|e| e["id"] == id.as_str())
        .cloned()
        .unwrap();
    assert_eq!(found["item"]["interests"], json!(["climbing", "hiking"]));
    let space = socialhub_client_core::uid();
    alice
        .post_json(
            "/spaces",
            json!({"id":space,"title":"Climbing gym","city":"Berlin","interests":["climbing"]}),
        )
        .unwrap();
    let spaces = alice.get("/spaces").unwrap();
    assert_eq!(spaces["spaces"][0]["interests"], json!(["climbing"]));
    // Without interests: an empty list.
    let plain = socialhub_client_core::uid();
    alice
        .post_json("/spaces", json!({"id":plain,"title":"Library"}))
        .unwrap();
    let spaces = alice.get("/spaces").unwrap();
    assert_eq!(spaces["spaces"][0]["interests"], json!([]));

    for bad in [
        json!(["not_a_real_interest"]),
        json!(["climbing", "climbing"]),
        json!([
            "climbing",
            "chess",
            "hiking",
            "football",
            "tennis",
            "basketball"
        ]),
        json!(["Sourdough baking"]),
    ] {
        fail(
            alice.post_json(
                "/spaces",
                json!({"id":socialhub_client_core::uid(),"title":"X","interests":bad}),
            ),
            "invalid_interest",
        );
        fail(
            alice.item_write("event", event(bad.clone()), "public", &[], None),
            "invalid_interest",
        );
    }
}
