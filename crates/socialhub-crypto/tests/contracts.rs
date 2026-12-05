use serde_json::{json, Value};
use socialhub_crypto::request;
fn call(v: Value) -> Value {
    request(&v).expect("operation should succeed")
}
fn op(adapter: &str, action: &str, state: Option<&Value>, extra: Value) -> Value {
    let mut v = json!({"op":"mls","adapter":adapter,"action":action});
    if let Some(s) = state {
        v["state"] = serde_json::from_slice(&serde_json::to_vec(s).unwrap()).unwrap();
    }
    for (k, val) in extra.as_object().unwrap() {
        v[k] = val.clone();
    }
    call(v)
}
fn pair(adapter: &str) -> (Value, Value) {
    let a = op(adapter, "new", None, json!({"identity":"alice:device-1"}));
    let b = op(adapter, "new", None, json!({"identity":"bob:device-1"}));
    let a = op(
        adapter,
        "create",
        Some(&a["state"]),
        json!({"group_id":"pair-001"}),
    );
    let a = op(
        adapter,
        "add",
        Some(&a["state"]),
        json!({"key_package":b["key_package"]}),
    );
    let b = op(
        adapter,
        "join",
        Some(&b["state"]),
        json!({"message":a["welcome"]}),
    );
    (a, b)
}
#[test]
fn both_adapters_direct_persist_reorder_replay_and_tamper() {
    for adapter in ["openmls", "openmls-pq", "mls-rs"] {
        let (mut a, mut b) = pair(adapter);
        let first = op(
            adapter,
            "send",
            Some(&a["state"]),
            json!({"plaintext":"Zmlyc3Q="}),
        );
        a = first.clone();
        let second = op(
            adapter,
            "send",
            Some(&a["state"]),
            json!({"plaintext":"c2Vjb25k"}),
        );
        b = op(
            adapter,
            "receive",
            Some(&b["state"]),
            json!({"message":second["message"]}),
        );
        assert_eq!(b["plaintext"], "c2Vjb25k");
        b = op(
            adapter,
            "receive",
            Some(&b["state"]),
            json!({"message":first["message"]}),
        );
        assert_eq!(b["plaintext"], "Zmlyc3Q=");
        assert!(request(&json!({"op":"mls","adapter":adapter,"action":"receive","state":b["state"],"message":first["message"]})).is_err(),"replay accepted by {adapter}");
        let back = op(
            adapter,
            "send",
            Some(&b["state"]),
            json!({"plaintext":"cmVwbHk="}),
        );
        let received = op(
            adapter,
            "receive",
            Some(&second["state"]),
            json!({"message":back["message"]}),
        );
        assert_eq!(received["plaintext"], "cmVwbHk=");
        assert!(request(&json!({"op":"mls","adapter":adapter,"action":"receive","state":received["state"],"message":"AAECAwQFBgc="})).is_err());
    }
}
#[test]
fn both_adapters_group_join_removal_and_archive_epoch() {
    for adapter in ["openmls", "openmls-pq", "mls-rs"] {
        let (a, mut b) = pair(adapter);
        let old = op(
            adapter,
            "export",
            Some(&a["state"]),
            json!({"context":"archive-epoch"}),
        );
        let c = op(adapter, "new", None, json!({"identity":"carol:device-1"}));
        let a = op(
            adapter,
            "add",
            Some(&a["state"]),
            json!({"key_package":c["key_package"]}),
        );
        b = op(
            adapter,
            "receive",
            Some(&b["state"]),
            json!({"message":a["message"]}),
        );
        let mut c = op(
            adapter,
            "join",
            Some(&c["state"]),
            json!({"message":a["welcome"]}),
        );
        let current = op(
            adapter,
            "export",
            Some(&c["state"]),
            json!({"context":"archive-epoch"}),
        );
        assert_ne!(old["key"], current["key"]);
        let a = op(adapter, "remove", Some(&a["state"]), json!({"index":1}));
        c = op(
            adapter,
            "receive",
            Some(&c["state"]),
            json!({"message":a["message"]}),
        );
        let msg = op(
            adapter,
            "send",
            Some(&a["state"]),
            json!({"plaintext":"cHJpdmF0ZQ=="}),
        );
        c = op(
            adapter,
            "receive",
            Some(&c["state"]),
            json!({"message":msg["message"]}),
        );
        assert_eq!(c["plaintext"], "cHJpdmF0ZQ==");
        assert!(request(&json!({"op":"mls","adapter":adapter,"action":"receive","state":b["state"],"message":msg["message"]})).is_err(),"removed reader accepted future content");
    }
}
#[test]
fn both_adapters_reject_competing_epoch_commits() {
    for adapter in ["openmls", "openmls-pq", "mls-rs"] {
        let (a, b) = pair(adapter);
        let c = op(adapter, "new", None, json!({"identity":"carol:device-1"}));
        let d = op(adapter, "new", None, json!({"identity":"dan:device-1"}));
        let aa = op(
            adapter,
            "add",
            Some(&a["state"]),
            json!({"key_package":c["key_package"]}),
        );
        let bb = op(
            adapter,
            "add",
            Some(&b["state"]),
            json!({"key_package":d["key_package"]}),
        );
        assert!(request(&json!({"op":"mls","adapter":adapter,"action":"receive","state":aa["state"],"message":bb["message"]})).is_err());
    }
}
#[test]
fn private_post_key_wrapper_cannot_be_opened_with_parent_author_key() {
    let alice = call(json!({"op":"random_key"}))["key"].clone();
    let bob = call(json!({"op":"random_key"}))["key"].clone();
    let post = call(json!({"op":"random_key"}))["key"].clone();
    let context = json!({"purpose":"post-key","post_id":"bob-reply","author_id":"bob","epoch_id":"bob-met-1"});
    let wrapper = call(json!({"op":"seal","key":bob,"plaintext":post,"context":context}));
    assert!(
        request(&json!({"op":"open","key":alice,"envelope":wrapper,"context":context})).is_err()
    );
    assert_eq!(
        call(json!({"op":"open","key":bob,"envelope":wrapper,"context":context}))["plaintext"],
        post
    );
    let changed = json!({"purpose":"post-key","post_id":"another-reply","author_id":"bob","epoch_id":"bob-met-1"});
    assert!(request(&json!({"op":"open","key":bob,"envelope":wrapper,"context":changed})).is_err());
}
#[test]
fn hpke_grant_is_recipient_and_context_bound() {
    let a = call(json!({"op":"receiving_keypair"}));
    let b = call(json!({"op":"receiving_keypair"}));
    let key = call(json!({"op":"random_key"}))["key"].clone();
    let ctx = json!({"purpose":"audience-grant","author_id":"alice","recipient_id":"bob","epoch_id":"met-1"});
    let grant =
        call(json!({"op":"grant_wrap","public_key":b["public_key"],"key":key,"context":ctx}));
    assert_eq!(
        call(json!({"op":"grant_open","private_key":b["private_key"],"grant":grant,"context":ctx}))
            ["key"],
        key
    );
    assert!(request(
        &json!({"op":"grant_open","private_key":a["private_key"],"grant":grant,"context":ctx})
    )
    .is_err());
    assert!(request(&json!({"op":"grant_open","private_key":b["private_key"],"grant":grant,"context":{"recipient_id":"mallory"}})).is_err());
}
#[test]
fn master_survives_password_rewrap_and_prf_wrapper() {
    let master = call(json!({"op":"random_key"}))["key"].clone();
    let context = json!({"purpose":"master","account_id":"alice"});
    let old = call(
        json!({"op":"password_wrap","password":"old password is long","key":master,"context":context}),
    );
    let recovered=call(json!({"op":"password_unwrap","password":"old password is long","wrapper":old,"context":context}))["key"].clone();
    assert_eq!(recovered, master);
    let new = call(
        json!({"op":"password_wrap","password":"new password is long","key":recovered,"context":context}),
    );
    assert_eq!(
        call(
            json!({"op":"password_unwrap","password":"new password is long","wrapper":new,"context":context})
        )["key"],
        master
    );
    assert!(request(&json!({"op":"password_unwrap","password":"wrong password long","wrapper":new,"context":context})).is_err());
    let prf = call(json!({"op":"random_key"}))["key"].clone();
    let wrapper = call(json!({"op":"prf_wrap","prf":prf,"key":master,"context":context}));
    assert_eq!(
        call(json!({"op":"prf_unwrap","prf":prf,"wrapper":wrapper,"context":context}))["key"],
        master
    );
    assert!(request(&json!({"op":"prf_unwrap","prf":call(json!({"op":"random_key"}))["key"],"wrapper":wrapper,"context":context})).is_err());
}
