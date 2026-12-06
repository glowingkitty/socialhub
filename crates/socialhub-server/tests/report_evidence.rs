//! Report evidence (docs/specs/report-evidence.md): a report on a post is verified against what
//! the server stores, a met / close-friends post through the author's key commitment, and a
//! malicious reporter's client can't add, swap or forge evidence against an author. Pictures a
//! reporter supplies for a chat, profile or message request stay unverified: a known-CSAM match
//! in them goes to a person with the reporter named first, and nobody is suspended by it.
mod common;
use base64::{engine::general_purpose::STANDARD, Engine};
use common::*;
use serde_json::{json, Value};
use socialhub_client_core::media::MemorySource;

fn system() -> System {
    System::configured(|s| {
        s.moderation.provider = "mock".into();
        s.csam.hash_providers = vec!["mock".into()];
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
    })
}

/// A generated picture (never external media): solid colour.
fn png(rgb: [u8; 3]) -> Vec<u8> {
    let mut out = std::io::Cursor::new(Vec::new());
    image::RgbImage::from_pixel(96, 96, image::Rgb(rgb))
        .write_to(&mut out, image::ImageFormat::Png)
        .unwrap();
    out.into_inner()
}

fn upload(c: &mut Sdk, bytes: &[u8]) -> Value {
    let m = c
        .prepare_media(&mut MemorySource(bytes), "post", None, None)
        .unwrap();
    c.upload_media(&m, &mut MemorySource(bytes)).unwrap();
    m
}

fn restricted(s: &System, account: &str) -> i64 {
    s.count(&format!(
        "SELECT count(*) FROM account_restrictions WHERE account_id='{account}'"
    ))
}

fn strikes(s: &System, account: &str) -> i64 {
    s.count(&format!(
        "SELECT count(*) FROM strikes WHERE account_id='{account}'"
    ))
}

#[test]
fn private_posts_carry_a_key_commitment_that_the_disclosed_key_must_match() {
    let s = system();
    let mut alice = s.user("re_alice", true);
    let mut bob = s.user("re_bob", true);
    connect(&mut alice, &mut bob);
    let calm = id(&alice.post("picnic on Sunday", "met", None).unwrap());
    let other = id(&alice.post("bring a blanket", "met", None).unwrap());

    // The signed header commits to the content key; the server stores only the commitment.
    let header = s.json(&format!("SELECT header FROM posts WHERE id='{calm}'"));
    let commitment = header["key_commitment"].as_str().unwrap();
    assert_eq!(STANDARD.decode(commitment).unwrap().len(), 32);
    let row = s.json(&format!(
        "SELECT row_to_json(p)::jsonb FROM posts p WHERE id='{calm}'"
    ));
    assert!(!row.to_string().contains("picnic"), "{row}");

    // A malicious client swaps in the (real) key of another post Bob can read: refused by
    // the commitment, nothing happens to Alice.
    let record = bob.get(&format!("/posts/{other}")).unwrap();
    let other_key = bob.post_key(&record).unwrap();
    fail(
        bob.report("post", &calm, "threat", "", json!({"post_key":other_key})),
        "evidence_does_not_match",
    );
    // A made-up key: refused too.
    fail(
        bob.report(
            "post",
            &calm,
            "threat",
            "",
            json!({"post_key":socialhub_client_core::encoded([9u8; 32])}),
        ),
        "evidence_does_not_match",
    );
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM reports WHERE target_id='{calm}'"
        )),
        0
    );

    // The honest report is verified through the commitment.
    let r = bob.report_post(&calm, "spam", "").unwrap();
    assert_eq!(r["restricted"], false, "{r}");
    let stored = s.json(&format!(
        "SELECT json_build_object('verified',verified,'evidence',evidence->>'evidence','text',evidence->>'text') FROM reports WHERE target_id='{calm}'"
    ));
    assert_eq!(stored["verified"], true);
    assert_eq!(stored["evidence"], "key_commitment");
    assert_eq!(stored["text"], "picnic on Sunday");
    assert_eq!(strikes(&s, &id(&alice.account)), 0);
}

#[test]
fn a_reporter_cannot_add_text_or_pictures_to_a_post_report() {
    let s = system();
    let mut alice = s.user("rf_alice", true);
    let mut bob = s.user("rf_bob", true);
    connect(&mut alice, &mut bob);
    let alice_id = id(&alice.account);
    let met = id(&alice.post("lovely evening", "met", None).unwrap());
    let public = id(&alice.post("sunset at the lake", "public", None).unwrap());
    let record = bob.get(&format!("/posts/{met}")).unwrap();
    let key = bob.post_key(&record).unwrap();
    let csam = STANDARD.encode(socialhub_server::csam::test_pattern());
    let explicit = STANDARD.encode(png([200, 40, 40]));

    // A modified client attaches pictures (here the mock CSAM pattern) or its own text to a
    // real, verified post report, trying to frame Alice: refused before any check runs.
    for target in [&met, &public] {
        for evidence in [
            json!({"post_key":key,"images":[csam]}),
            json!({"images":[explicit]}),
            json!({"text":"I will hurt you"}),
        ] {
            let mut evidence = evidence;
            if target == &public {
                evidence.as_object_mut().unwrap().remove("post_key");
            }
            fail(
                bob.report("post", target, "child_safety", "", evidence),
                "evidence_not_accepted",
            );
        }
    }
    // A post key can't be passed off as evidence for a profile either.
    fail(
        bob.report(
            "profile",
            &alice_id,
            "harassment",
            "",
            json!({"post_key":key}),
        ),
        "evidence_not_accepted",
    );

    // Alice is untouched: no suspension, no strike, no CSAM record, both posts still up.
    assert_eq!(restricted(&s, &alice_id), 0);
    assert_eq!(strikes(&s, &alice_id), 0);
    assert_eq!(s.count("SELECT count(*) FROM csam_reports"), 0);
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM posts WHERE id IN ('{met}','{public}') AND status='published'"
        )),
        2
    );
    // The honest report of the public post is checked against the stored text.
    let r = bob.report_post(&public, "spam", "").unwrap();
    assert_eq!(r["restricted"], false, "{r}");
    assert_eq!(
        s.json(&format!(
            "SELECT evidence->'evidence' FROM reports WHERE target_id='{public}'"
        )),
        json!("stored_public")
    );
}

#[test]
fn unverified_csam_goes_to_a_person_with_the_reporter_first_and_suspends_nobody() {
    let s = system();
    let mut alice = s.user("ru_alice", true);
    let mut bob = s.user("ru_bob", true);
    connect(&mut alice, &mut bob);
    let alice_id = id(&alice.account);
    let bob_id = id(&bob.account);
    let csam = STANDARD.encode(socialhub_server::csam::test_pattern());

    // Bob reports Alice's profile with pictures from his device that match known CSAM.
    let r = bob
        .report(
            "profile",
            &alice_id,
            "child_safety",
            "",
            json!({"text":"her profile","images":[csam]}),
        )
        .unwrap();
    assert_eq!(r["result"], "review", "{r}");
    let record = s.json(
        "SELECT json_build_object('account',account_id,'related',related_account_id,'verified',verified,'status',status,'context',context,'hashes',cardinality(image_hashes)) FROM csam_reports",
    );
    assert_eq!(
        record["account"],
        bob_id.as_str(),
        "the reporter supplied it: named first"
    );
    assert_eq!(record["related"], alice_id.as_str());
    assert_eq!(record["verified"], false);
    assert_eq!(record["status"], "to_review");
    assert_eq!(record["context"], "report_unverified");
    assert_eq!(record["hashes"], 1);
    // A report row for the person reviewing it, without the pictures.
    let report = s.json(&format!(
        "SELECT json_build_object('status',status,'verified',verified,'csam',verdict->>'csam','evidence',evidence::text) FROM reports WHERE id='{}'",
        r["id"].as_str().unwrap()
    ));
    assert_eq!(report["status"], "open");
    assert_eq!(report["verified"], false);
    assert_eq!(report["csam"], "unverified_match");
    assert!(!report["evidence"].as_str().unwrap().contains(&csam[..40]));
    // Nobody is suspended or struck automatically: a person decides.
    assert_eq!(restricted(&s, &alice_id), 0);
    assert_eq!(restricted(&s, &bob_id), 0);
    assert_eq!(strikes(&s, &alice_id), 0);

    // A chat message report always gets a record too (it has no subject on the server).
    bob.report(
        "message",
        &uuid::Uuid::new_v4().to_string(),
        "child_safety",
        "",
        json!({"text":"look","images":[STANDARD.encode(socialhub_server::csam::test_pattern())]}),
    )
    .unwrap();
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM csam_reports WHERE account_id='{bob_id}' AND NOT verified AND related_account_id IS NULL"
        )),
        1
    );
    assert_eq!(restricted(&s, &bob_id), 0);
}

#[test]
fn verified_csam_in_an_authors_own_private_post_still_suspends_the_author() {
    let s = system();
    let mut alice = s.user("rv_alice", true);
    let mut bob = s.user("rv_bob", true);
    connect(&mut alice, &mut bob);
    let alice_id = id(&alice.account);
    let media = upload(&mut alice, &socialhub_server::csam::test_pattern());
    let post = id(&alice
        .post_with_media("look", "met", None, &[media])
        .unwrap());
    let r = bob.report_post(&post, "child_safety", "").unwrap();
    assert_eq!(r["result"], "removed", "{r}");
    let record = s.json(
        "SELECT json_build_object('account',account_id,'verified',verified,'status',status) FROM csam_reports",
    );
    assert_eq!(record["account"], alice_id.as_str());
    assert_eq!(record["verified"], true);
    assert_eq!(record["status"], "to_report");
    assert_eq!(restricted(&s, &alice_id), 1);
    assert_eq!(
        s.count(&format!("SELECT count(*) FROM posts WHERE id='{post}'")),
        0,
        "purged at once"
    );
}

#[test]
fn readers_refuse_a_post_whose_author_committed_to_another_key() {
    // A malicious author could commit to a wrong key so that honest reports fail. Readers
    // check the commitment and refuse such a post, so nobody sees content they can't report.
    let s = system();
    let mut alice = s.user("rc_alice", true);
    let mut bob = s.user("rc_bob", true);
    connect(&mut alice, &mut bob);
    let post = id(&alice.post("hello", "met", None).unwrap());
    let mut record = bob.get(&format!("/posts/{post}")).unwrap();
    assert!(bob.post_key(&record).is_ok());
    // The commitment is signed and bound into the encryption context: changing it in transit
    // makes the post unreadable. (An author who seals with a wrong commitment from the start is
    // caught by the commitment check itself: client-core `check_key_commitment` unit test.)
    record["header"]["key_commitment"] = json!(STANDARD.encode([1u8; 32]));
    assert!(bob.post_key(&record).is_err());
    assert!(bob.read_post(&record).is_err());
}
