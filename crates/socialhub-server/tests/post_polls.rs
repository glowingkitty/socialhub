mod common;
use common::*;
use serde_json::json;

#[test]
fn public_questionnaire_counts_one_ballot_per_account() {
    let s = System::configured(|settings| {
        settings.moderation.provider = "mock".into();
        settings.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
    });
    let mut author = s.user("poll_author", true);
    let mut voter = s.user("poll_voter", true);
    let mut viewer = s.client();
    let survey = json!({
        "text": "Help choose a name.",
        "poll": {"questions": [
            {"prompt":"Which name?", "options":["Harbour", "Garden"]},
            {"prompt":"Where should we meet?", "options":["Berlin", "Porto", "Paris"]}
        ]}
    });
    fail(
        author.post_payload(survey.clone(), "met", None),
        "public_poll_required",
    );
    let post = author.post_payload(survey, "public", None).unwrap();
    assert_eq!(post["status"], "published");
    let id = id(&post);
    assert_eq!(
        viewer.post_poll(&id).unwrap()["totals"],
        json!([[0, 0], [0, 0, 0]])
    );
    fail(viewer.vote_in_post_poll(&id, &[0, 1]), "401");
    fail(
        voter.vote_in_post_poll(&id, &[0, 3]),
        "invalid_post_poll_answers",
    );
    let vote = voter.vote_in_post_poll(&id, &[0, 1]).unwrap();
    assert_eq!(vote["totals"], json!([[1, 0], [0, 1, 0]]));
    let changed = voter.vote_in_post_poll(&id, &[1, 0]).unwrap();
    assert_eq!(changed["totals"], json!([[0, 1], [1, 0, 0]]));
    assert_eq!(changed["answers"], json!([1, 0]));
    assert_eq!(
        viewer.post_poll(&id).unwrap()["answers"],
        serde_json::Value::Null
    );
    fail(
        author.change_post_audience(&id, "met"),
        "post_poll_audience_fixed",
    );
    author.delete_post(&id).unwrap();
    fail(viewer.post_poll(&id), "404");
}
