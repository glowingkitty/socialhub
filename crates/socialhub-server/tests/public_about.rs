//! The public "about me" text and public messenger links on the public profile (About me,
//! edited in place on the own profile). The private text and links stay in the end-to-end
//! encrypted private profile and are covered by `private_profile.rs`.
mod common;
use common::*;
use serde_json::json;

fn system() -> System {
    System::configured(|settings| {
        settings.anonymous_pow_bits = 0;
        settings.moderation.provider = "mock".into();
    })
}

#[test]
fn the_public_about_text_is_checked_saved_and_shown_on_the_public_profile() {
    let s = system();
    let mut owner = s.user("about_owner", false);
    let mut viewer = s.user("about_viewer", false);
    owner
        .set_public_profile(json!({"name":"Ari","city":"Berlin","city_point":[52.52,13.405]}))
        .unwrap();

    // Only the fields sent change: the name and city stay.
    let saved = owner
        .set_public_profile(json!({"about":"I build bikes and bake bread.\nSay hi!"}))
        .unwrap();
    assert_eq!(saved["about"], "I build bikes and bake bread.\nSay hi!");
    assert_eq!(saved["name"], "Ari");
    assert_eq!(saved["city"], "Berlin");
    let id = owner.account["id"].as_str().unwrap().to_owned();
    let public = viewer.directory_person(&id).unwrap();
    assert_eq!(public["about"], "I build bikes and bake bread.\nSay hi!");

    // A text that breaks the guidelines is refused and nothing changes (no strike).
    let refused = owner
        .set_public_profile(json!({"about":"you are worthless"}))
        .unwrap_err()
        .to_string();
    assert!(refused.contains("about_guidelines"), "{refused}");
    assert_eq!(
        owner.public_profile().unwrap()["about"],
        "I build bikes and bake bread.\nSay hi!"
    );

    // Too long is refused; empty clears.
    let long = "a".repeat(501);
    assert!(owner
        .set_public_profile(json!({ "about": long }))
        .unwrap_err()
        .to_string()
        .contains("invalid_public_about"));
    let cleared = owner.set_public_profile(json!({"about":""})).unwrap();
    assert!(cleared["about"].is_null());
    assert_eq!(cleared["name"], "Ari");
}

#[test]
fn public_messenger_links_are_validated_and_shown_to_everyone() {
    let s = system();
    let mut owner = s.user("links_owner", false);
    let mut viewer = s.user("links_viewer", false);
    let saved = owner
        .set_public_profile(json!({"links":[
            {"platform":"instagram","raw":"ari.bikes","href":"https://instagram.com/ari.bikes","label":"@ari.bikes"},
            {"platform":"email","raw":"ari@example.org","href":"mailto:ari@example.org"}
        ]}))
        .unwrap();
    assert_eq!(saved["links"].as_array().unwrap().len(), 2);
    let id = owner.account["id"].as_str().unwrap().to_owned();
    let public = viewer.directory_person(&id).unwrap();
    assert_eq!(
        public["links"][0]["href"],
        "https://instagram.com/ari.bikes"
    );
    assert_eq!(public["links"][1]["platform"], "email");

    // Unsafe schemes and unknown platforms are refused.
    for bad in [
        json!({"platform":"link","raw":"x","href":"javascript:alert(1)"}),
        json!({"platform":"myspace","raw":"x"}),
    ] {
        let error = owner
            .set_public_profile(json!({ "links": [bad] }))
            .unwrap_err()
            .to_string();
        assert!(error.contains("invalid_public_link"), "{error}");
    }
    // The directory list stays lean: no about text or links per entry.
    let page = viewer.directory(None, 0).unwrap();
    for entry in page["people"].as_array().unwrap() {
        assert!(entry.get("links").is_none() && entry.get("about").is_none());
    }
    let cleared = owner.set_public_profile(json!({"links":[]})).unwrap();
    assert_eq!(cleared["links"], json!([]));
}
