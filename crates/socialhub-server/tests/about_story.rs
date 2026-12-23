//! The About me story (docs/specs/private-profile.md "About me story"): public items on the public
//! profile (validated, answers checked against the guidelines, links only to the owner's own
//! public project and posts), private items in the end-to-end encrypted private profile (never
//! readable on the server), the public list kept when other fields are saved.
mod common;
use common::*;
use serde_json::{json, Value};

fn system() -> System {
    System::configured(|settings| {
        settings.anonymous_pow_bits = 0;
        settings.moderation.provider = "mock".into();
        settings.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
    })
}

fn prompt(id: &str, prompt: &str, answer: &str) -> Value {
    json!({"id":id,"kind":"prompt","prompt":prompt,"answer":answer})
}

#[test]
fn public_story_items_are_checked_ordered_and_shown_to_everyone() {
    let s = system();
    let mut owner = s.user("story_owner", false);
    let mut friend = s.user("story_friend", false);
    let mut stranger = s.user("story_stranger", false);
    connect(&mut owner, &mut friend);
    let owner_id = id(&owner.account);

    let public_post = id(&owner.post("Sunset over the canal", "public", None).unwrap());
    let met_post = id(&owner.post("Our picnic", "met", None).unwrap());
    let project = owner
        .item_write(
            "project",
            json!({"title":"Repair café","text":"Fixing things together."}),
            "public",
            &[],
            None,
        )
        .unwrap();
    assert_eq!(project["status"], "published", "{project}");
    let project = id(&project);
    let private_project = id(&owner
        .item_write(
            "project",
            json!({"title":"Secret garden","text":"Only for friends."}),
            "met",
            &[],
            None,
        )
        .unwrap());

    // Saved in order; other public fields stay.
    owner
        .set_public_profile(json!({"about":"Hello there."}))
        .unwrap();
    let story = json!([
        prompt("ab12", "happiest_when", "  Cycling along the river at dawn. "),
        {"id":"cd34","kind":"project","project":project},
        {"id":"ef56","kind":"photos","posts":[public_post]},
        prompt("gh78", "ask_me_about", "Sourdough and bike repair."),
    ]);
    let saved = owner.set_public_profile(json!({ "story": story })).unwrap();
    assert_eq!(saved["about"], "Hello there.");
    assert_eq!(
        saved["story"][0]["answer"],
        "Cycling along the river at dawn."
    );
    let ids: Vec<&str> = saved["story"]
        .as_array()
        .unwrap()
        .iter()
        .map(|i| i["id"].as_str().unwrap())
        .collect();
    assert_eq!(ids, ["ab12", "cd34", "ef56", "gh78"]);

    // Keep-if-absent: saving the about text keeps the story.
    let saved = owner
        .set_public_profile(json!({"about":"Hello again."}))
        .unwrap();
    assert_eq!(saved["story"].as_array().unwrap().len(), 4);

    // Everyone sees the public items in order (connections and strangers alike).
    for viewer in [&mut friend, &mut stranger] {
        let person = viewer.directory_person(&owner_id).unwrap();
        assert_eq!(person["story"], saved["story"]);
    }
    // The list stays lean.
    let page = stranger.directory(None, 0).unwrap();
    for entry in page["people"].as_array().unwrap() {
        assert!(entry.get("story").is_none());
    }

    // A public item may not point at something private or someone else's.
    let friend_post = id(&friend.post("Not yours", "public", None).unwrap());
    for item in [
        json!({"id":"zz99","kind":"photos","posts":[met_post]}),
        json!({"id":"zz99","kind":"photos","posts":[friend_post]}),
        json!({"id":"zz99","kind":"project","project":private_project}),
        json!({"id":"zz99","kind":"project","project":public_post}),
    ] {
        let error = owner
            .set_public_profile(json!({ "story": [item] }))
            .unwrap_err()
            .to_string();
        assert!(error.contains("story_item_not_public"), "{error}");
    }

    // Answers are checked like the public about text: a refusal saves nothing (no strike).
    let error = owner
        .set_public_profile(json!({"story":[prompt("ab12","happiest_when","you are worthless")]}))
        .unwrap_err()
        .to_string();
    assert!(error.contains("about_guidelines"), "{error}");
    assert_eq!(
        owner.public_profile().unwrap()["story"]
            .as_array()
            .unwrap()
            .len(),
        4
    );
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM strikes WHERE account_id='{owner_id}'"
        )),
        0
    );

    // Shape errors.
    for (story, code) in [
        (
            json!([prompt("ab12", "not_a_prompt", "x")]),
            "unknown_story_prompt",
        ),
        (
            json!([prompt("ab12", "proud_of", "")]),
            "invalid_story_answer",
        ),
        (
            json!([prompt("ab12", "proud_of", &"x".repeat(251))]),
            "invalid_story_answer",
        ),
        (
            json!([
                prompt("ab12", "proud_of", "a"),
                prompt("ab12", "proud_of", "b")
            ]),
            "invalid_story",
        ),
        (
            json!([{"id":"ab12","kind":"project","project":project,"after":null}]),
            "invalid_story",
        ),
        (
            json!((0..13)
                .map(|i| prompt(&format!("item{i}"), "proud_of", "x"))
                .collect::<Vec<_>>()),
            "too_many_story_items",
        ),
    ] {
        let error = owner
            .set_public_profile(json!({ "story": story }))
            .unwrap_err()
            .to_string();
        assert!(error.contains(code), "{code}: {error}");
    }

    // An empty list clears it.
    let cleared = owner.set_public_profile(json!({"story":[]})).unwrap();
    assert_eq!(cleared["story"], json!([]));
    assert_eq!(cleared["about"], "Hello again.");
}

#[test]
fn private_story_items_are_sealed_and_open_only_with_the_profile_key() {
    let s = system();
    let mut owner = s.user("story_sealed", false);
    let mut friend = s.user("story_reader", false);
    let mut stranger = s.user("story_outsider", false);
    let owner_id = id(&owner.account);
    let met_post = id(&owner.post("Our picnic", "met", None).unwrap());

    let story = json!([
        prompt("ab12", "my_neighbourhood", "The bakery on Hiddenlane opens at six."),
        {"id":"cd34","kind":"photos","posts":[met_post],"after":"zz99"},
    ]);
    owner
        .set_private_profile(&json!({"name":"Ari","story":story}))
        .unwrap();
    // Only ciphertext on the server.
    let stored = s.json("SELECT to_json(array_agg(packet::text)) FROM private_profiles");
    assert!(!stored.to_string().contains("Hiddenlane"), "{stored}");

    // Someone with the QR key opens it, in order and with the anchor.
    let code = owner.connection_code_with_profile().unwrap();
    let token = code["token"].as_str().unwrap().to_owned();
    // The by-code path old apps still use (PA-4: new codes carry no key; it's the owner's).
    assert!(code["profile_key"].is_null());
    let key = owner.private_profile_qr_key().unwrap();
    let opened = friend.private_profile_fetch(&token, &key).unwrap();
    assert_eq!(
        opened["shared"]["story"][0]["answer"],
        "The bakery on Hiddenlane opens at six."
    );
    assert_eq!(opened["shared"]["story"][1]["after"], "zz99");
    // Without the key there is nothing to open.
    fail(
        stranger.private_profile_refresh(&owner_id),
        "no_profile_key",
    );

    // Invalid private items never leave the device.
    for (story, code) in [
        (json!([prompt("ab12", "nope", "x")]), "unknown_story_prompt"),
        (
            json!([{"id":"ab12","kind":"photos","posts":["not-an-id"]}]),
            "invalid_story",
        ),
    ] {
        let error = owner
            .set_private_profile(&json!({ "story": story }))
            .unwrap_err()
            .to_string();
        assert!(error.contains(code), "{code}: {error}");
    }
}
