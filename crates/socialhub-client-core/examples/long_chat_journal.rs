//! Generate a fresh, synthetic browser journal for the offline UI benchmark.
//! The optional API URL identifies the target build. The generator never contacts that URL.
use anyhow::{bail, Result};
use serde_json::{json, Value};
use socialhub_client_core::{Client, Request, Response, Transport};

struct Offline;
impl Transport for Offline {
    fn request(&mut self, _: Request) -> Result<Response> {
        bail!("fixture_network_disabled")
    }
}

fn main() -> Result<()> {
    let api_url = std::env::args()
        .nth(1)
        .unwrap_or_else(|| "http://localhost:8017".into());
    let mut client = Client::new(&api_url, Offline)?;
    client.create_bundle("synthetic chat fixture password", None)?;
    let owner = client.bundle["account_id"].clone();
    client.account = json!({"id":owner, "username":"fixtureowner", "signing_public_key":client.bundle["signing_public_key"]});
    client.revision = json!(1);
    client.email = json!("fixtureowner@example.test");
    let chat = "6a279347-ab92-44fd-86d5-ce47ad7a893b";
    let peer = "ef7dda16-ccdd-45df-8ce6-374bb1162255";
    let rows = (0..10_000).map(|i| {
        let body = match i % 40 {
            0 => json!({"media":[{"kind":"image","width":96,"height":64}]}),
            1 => json!({"media":[{"kind":"audio","duration_ms":1000,"waveform":[8,54,170,32,144,72]}]}),
            2 => json!({"media":[{"kind":"file","filename":"Workshop plan.pdf","mime":"application/pdf","pages":2}]}),
            3 => json!({"text":"https://example.test/workshop","link_preview":{"title":"Workshop","description":"Example preview"}}),
            4 => json!({"call":{"media":"audio","outcome":"completed","seconds":45,"caller":peer}}),
            _ => json!({"text":format!("Encrypted workshop note {}",i + 1)}),
        };
        json!({"id":format!("long-{i}"), "sequence":i + 1,
            "sender_id":if i % 2 == 0 {owner.clone()} else {json!(peer)},
            "created_at":chrono::DateTime::from_timestamp(1_735_689_600 + i * 60, 0).unwrap().to_rfc3339(),
            "body":body})
    }).collect();
    client.state["history"][chat] = Value::Array(rows);
    client.state["request_chats"][chat] = json!({"none":true});
    // These are newly minted synthetic keys and belong only to this one disposable test context.
    let output = json!({"account":owner,"chat":chat,"peer":peer,"record":client.encrypted_record()?,"master":client.master});
    serde_json::to_writer(std::io::stdout().lock(), &output)?;
    Ok(())
}
