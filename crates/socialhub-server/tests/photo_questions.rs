//! Routine peer photo questions ("Does this photo look like them?"): only people met in person
//! (QR) are asked, at most one question a week per person, "Not sure" closes a question without a
//! vote, and reports never change who is asked or when (owner rule, 19 Dec 2026). All pictures
//! are generated here.
mod common;
use common::*;
use serde_json::{json, Value};

fn system() -> System {
    System::configured(|s| {
        s.moderation.provider = "mock".into();
        s.moderation.admin_email = Some("admin@example.test".into());
        s.ai_detection.provider = "mock".into();
        s.csam.hash_providers = vec!["mock".into()];
        s.csam.classifier = "mock".into();
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
    })
}

fn picture(w: u32, h: u32, bg: [u8; 3], fg: [u8; 3]) -> Vec<u8> {
    let img = image::RgbImage::from_fn(w, h, |x, y| {
        image::Rgb(
            if x > w / 3 && x < 2 * w / 3 && y > h / 4 && y < 3 * h / 4 {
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

fn set_photo(c: &mut Sdk, bg: [u8; 3]) {
    let fg = [224, 172, 105];
    c.set_private_profile_image_checked(
        &picture(213, 160, bg, fg),
        &picture(1365, 1024, bg, fg),
        &picture(2048, 1536, bg, fg),
    )
    .unwrap();
}

/// Everything that decides who is asked and when, per question.
fn snapshot(s: &System, subject: &str) -> Value {
    s.json(&format!(
        "SELECT coalesce(json_agg(json_build_object('check',check_id,'voter',voter_id,'due',due_at,'notified',notified_at) ORDER BY voter_id),'[]') FROM profile_photo_questions WHERE subject_id='{subject}'"
    ))
}

fn offered(c: &mut Sdk) -> Vec<Value> {
    c.photo_questions().unwrap()["questions"]
        .as_array()
        .unwrap()
        .clone()
}

#[test]
fn only_people_met_in_person_are_asked_and_at_most_once_a_week() {
    let s = system();
    let mut alice = s.user("pqalice", true);
    let mut carol = s.user("pqcarol", true);
    let mut bob = s.user("pqbob", true);
    let outsider = s.user("pqoutsider", true);
    let (alice_id, carol_id, bob_id) = (id(&alice.account), id(&carol.account), id(&bob.account));
    set_photo(&mut alice, [90, 150, 210]);
    set_photo(&mut carol, [60, 140, 60]);
    connect(&mut alice, &mut bob);
    connect(&mut carol, &mut bob);
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM profile_photo_questions WHERE voter_id='{}'",
            id(&outsider.account)
        )),
        0,
        "nobody who never met them is asked"
    );
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM profile_photo_questions WHERE voter_id='{bob_id}'"
        )),
        2
    );
    // Not due yet: nothing is offered.
    s.maintain();
    assert!(offered(&mut bob).is_empty());

    s.sql(&format!(
        "UPDATE profile_photo_questions SET due_at=now()-interval '1 minute' WHERE voter_id='{bob_id}'"
    ));
    s.maintain();
    s.maintain();
    let first = offered(&mut bob);
    assert_eq!(first.len(), 1, "one question a week: {first:?}");
    let person = first[0]["person"].as_str().unwrap().to_owned();
    assert!(person == alice_id || person == carol_id);
    let check = first[0]["check_id"].as_str().unwrap().to_owned();
    assert!(
        first[0].get("name").is_none(),
        "the server sends no context"
    );

    // "Not sure": closed without a vote; the prompt goes away.
    bob.answer_photo_question(&person, &check, "unsure")
        .unwrap();
    assert!(bob.answer_photo_question(&person, &check, "yes").is_err());
    assert!(offered(&mut bob).is_empty());
    assert_eq!(
        bob.profile_image_status(&person).unwrap()["confirmation"]["prompt"],
        json!(null)
    );
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM profile_photo_questions WHERE check_id='{check}' AND answer IS NOT NULL"
        )),
        0
    );
    assert!(bob.answer_photo_question(&person, &check, "maybe").is_err());

    // Still inside the week: the other question waits.
    s.maintain();
    assert!(offered(&mut bob).is_empty());
    s.sql(&format!(
        "UPDATE profile_photo_questions SET notified_at=now()-interval '8 days' WHERE voter_id='{bob_id}' AND notified_at IS NOT NULL"
    ));
    s.maintain();
    let second = offered(&mut bob);
    assert_eq!(second.len(), 1);
    assert_ne!(second[0]["person"].as_str().unwrap(), person);
    let other = second[0]["person"].as_str().unwrap().to_owned();
    bob.answer_photo_question(&other, second[0]["check_id"].as_str().unwrap(), "yes")
        .unwrap();
    assert!(offered(&mut bob).is_empty());
}

#[test]
fn reports_never_change_who_is_asked_or_when() {
    let s = system();
    let mut alice = s.user("pqreported", true);
    let mut bob = s.user("pqvoter1", true);
    let mut carol = s.user("pqvoter2", true);
    let mut dave = s.user("pqreporter", true);
    let alice_id = id(&alice.account);
    set_photo(&mut alice, [200, 120, 90]);
    connect(&mut alice, &mut bob);
    connect(&mut alice, &mut carol);
    connect(&mut alice, &mut dave);
    let before = snapshot(&s, &alice_id);
    assert_eq!(before.as_array().unwrap().len(), 3);

    // Reports of her profile from people who met her and from her photo's voters.
    for (reporter, reason) in [(&mut dave, "spam"), (&mut bob, "other")] {
        let _ = reporter.report(
            "profile",
            &alice_id,
            reason,
            "",
            json!({"text":"routine test"}),
        );
    }
    s.maintain();
    assert_eq!(
        snapshot(&s, &alice_id),
        before,
        "a report adds, moves or offers no question"
    );

    // Once due, each voter gets the same single routine offer as without a report.
    s.sql(&format!(
        "UPDATE profile_photo_questions SET due_at=now()-interval '1 minute' WHERE subject_id='{alice_id}'"
    ));
    s.maintain();
    for c in [&mut bob, &mut carol, &mut dave] {
        let q = offered(c);
        assert_eq!(q.len(), 1);
        assert_eq!(q[0]["person"], json!(alice_id));
    }
}
