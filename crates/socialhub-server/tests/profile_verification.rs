//! The old signed liveness submission cannot set a profile badge.
mod common;
use common::*;
use serde_json::json;

#[test]
fn legacy_profile_liveness_submission_is_closed() {
    let s = System::configured(|settings| {
        settings.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
    });
    let mut alice = s.user("alice", true);
    // The static web fallback accepts GET only once the legacy API is removed.
    fail(put(&mut alice, "/me/verification", json!({})), "405");
    assert_eq!(s.count("SELECT count(*) FROM profile_verifications"), 0);
}
