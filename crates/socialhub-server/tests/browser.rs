mod common;
use common::*;
use serde_json::{json, Value};
use socialhub_client_core::{crypto, decode_json, digest};
use std::{
    io::{BufRead, BufReader, Write},
    path::PathBuf,
    process::{Command, Stdio},
};

/// Node is test tooling only. Secrets cross the process boundary on stdin,
/// never through process arguments, environment variables, or fixture files.
fn browser(fixture: Value) -> Value {
    browser_with(fixture, |_| panic!("Unexpected browser command"))
}
fn browser_with(fixture: Value, mut command: impl FnMut(&str) -> Value) -> Value {
    let root = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../..");
    let mut child = Command::new("node")
        .arg(root.join("tests/browser-parity.mjs"))
        .current_dir(&root)
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .expect("Node with frontend Playwright dependency must be installed");
    let mut input = child.stdin.take().unwrap();
    writeln!(input, "{}", serde_json::to_string(&fixture).unwrap()).unwrap();
    let mut output_lines = BufReader::new(child.stdout.take().unwrap());
    let mut result = None;
    loop {
        let mut line = String::new();
        if output_lines.read_line(&mut line).unwrap() == 0 {
            break;
        }
        let message: Value = serde_json::from_str(&line).expect("browser IPC JSON");
        if let Some(action) = message["command"].as_str() {
            let reply = match action.strip_prefix("email_code:") {
                Some(id) => json!({"code": mailbox_code(id)}),
                None => command(action),
            };
            writeln!(input, "{}", serde_json::to_string(&reply).unwrap()).unwrap();
        } else {
            result = Some(message["result"].clone());
            break;
        }
    }
    drop(input);
    let output = child
        .wait_with_output()
        .expect("wait for browser acceptance");
    assert!(
        output.status.success(),
        "Browser acceptance failed:\n{}",
        String::from_utf8_lossy(&output.stderr)
    );
    result.expect("browser returned its result")
}

fn wasm_case(family: &str, adapter: &str) {
    let s = System::new();
    let mut alice = s.user_adapter("alice", true, adapter);
    let mut bob = s.user_adapter("bobby", true, adapter);
    bob.save_record(
        &json!({"name":"browser restored contact"}),
        "contact",
        None,
        0,
    )
    .unwrap();
    connect(&mut alice, &mut bob);
    let post = id(&alice
        .post("encrypted native to browser post", "met", None)
        .unwrap());
    let mut chat = String::new();
    let result = browser_with(
        json!({"mode":"wasm","browser":family,"adapter":adapter,"base":s.base,
        "email":bob.email,"password":PASSWORD,"post":post}),
        |action| {
            assert_eq!(action, "ready_for_chat");
            chat = alice.create_chat(&[id(&bob.account)]).unwrap();
            alice
                .send_chat(&chat, "native Rust to browser WASM")
                .unwrap();
            json!({"chat":chat})
        },
    );
    assert_eq!(result["adapter"], adapter);
    assert_eq!(
        messages(&mut alice, &chat),
        vec![
            "native Rust to browser WASM",
            "browser WASM to native Rust",
            "after browser restart"
        ]
    );
    assert_eq!(
        post_body(&mut alice, result["reply_id"].as_str().unwrap())["text"],
        "encrypted browser reply"
    );
    if family == "chromium" {
        assert_eq!(result["prf"], true);
        assert_eq!(
            s.count("SELECT count(*) FROM passkeys WHERE verified AND wrapper IS NOT NULL"),
            1
        );
        assert!(s.count("SELECT count(*) FROM challenges WHERE used AND payload->>'purpose'='passkey-login'") >= 2);
    }
}

#[test]
fn chromium_openmls_native_wasm_prf_reload() {
    wasm_case("chromium", "openmls");
}
#[test]
fn chromium_mls_rs_native_wasm_prf_reload() {
    wasm_case("chromium", "mls-rs");
}
#[test]
fn firefox_openmls_native_wasm_reload() {
    wasm_case("firefox", "openmls");
}
#[test]
fn firefox_mls_rs_native_wasm_reload() {
    wasm_case("firefox", "mls-rs");
}
#[test]
fn webkit_openmls_native_wasm_reload() {
    wasm_case("webkit", "openmls");
}
#[test]
fn webkit_mls_rs_native_wasm_reload() {
    wasm_case("webkit", "mls-rs");
}

#[test]
fn minimal_web_login_contact_ui() {
    let s = System::new();
    let mut alice = s.user("alice", false);
    let result =
        browser(json!({"mode":"minimal-ui","base":s.base,"email":alice.email,"password":PASSWORD}));
    assert_eq!(result["saved"], true);
    assert_eq!(
        alice.records("contact").unwrap()[0]["data"]["phone"],
        "+49123456"
    );
}

#[test]
fn indexeddb_stale_writer_blocks_before_network() {
    let s = System::new();
    let alice = s.user("alice", false);
    let result = browser(
        json!({"mode":"stale-writer","base":s.base,"email":alice.email,"password":PASSWORD}),
    );
    assert_eq!(result["blocked"], true);
}

#[test]
fn device_pairing_requires_explicit_approval_and_recipient_key() {
    let s = System::new();
    let mut alice = s.user("alice", false);
    let keys = crypto(json!({}), "receiving_keypair").unwrap();
    let pair = alice
        .post_json(
            "/pairing",
            json!({"receiving_public_key":keys["public_key"]}),
        )
        .unwrap();
    let fields = json!({"purpose":"device-pair","pair_id":pair["id"],"receiving_public_key":keys["public_key"]});
    let poll = reqwest::blocking::Client::new();
    let url = format!("{}/pairing/{}", s.base, id(&pair));
    assert_eq!(
        poll.get(&url)
            .header("X-Pair-Token", "wrong")
            .send()
            .unwrap()
            .status(),
        404
    );
    let result = browser(
        json!({"mode":"pairing","base":s.base,"email":alice.email,"password":PASSWORD,
        "fields":fields,"code":&digest(&fields).unwrap()[..12],"poll_token":pair["poll_token"]}),
    );
    assert_eq!(result["approved"], true);
    let token = pair["poll_token"].as_str().unwrap();
    let approved: Value = poll
        .get(&url)
        .header("X-Pair-Token", token)
        .send()
        .unwrap()
        .error_for_status()
        .unwrap()
        .json()
        .unwrap();
    let again: Value = poll
        .get(&url)
        .header("X-Pair-Token", token)
        .send()
        .unwrap()
        .error_for_status()
        .unwrap()
        .json()
        .unwrap();
    assert_eq!(approved, again, "polling consumed device approval");
    let context = json!({"purpose":"device-pair-approval","pair_id":pair["id"],"account_id":alice.account["id"],"receiving_public_key":keys["public_key"]});
    assert_eq!(approved["packet"]["message"]["context"], context);
    crypto(json!({"public_key":alice.account["signing_public_key"],"message":approved["packet"]["message"],"signature":approved["packet"]["signature"]}),"verify").unwrap();
    let opened=crypto(json!({"private_key":keys["private_key"],"grant":approved["packet"]["message"]["envelope"],"context":context}),"grant_open").unwrap();
    assert_eq!(decode_json(&opened["key"]).unwrap()["master"], alice.master);
    let wrong = crypto(json!({}), "receiving_keypair").unwrap();
    assert!(crypto(json!({"private_key":wrong["private_key"],"grant":approved["packet"]["message"]["envelope"],"context":context}),"grant_open").is_err());
    poll.post(format!("{url}/complete"))
        .header("X-Pair-Token", token)
        .send()
        .unwrap()
        .error_for_status()
        .unwrap();
    assert_eq!(
        poll.get(&url)
            .header("X-Pair-Token", token)
            .send()
            .unwrap()
            .status(),
        404
    );
}
