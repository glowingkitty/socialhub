use serde_json::{json, Value};
use socialhub_crypto::request;
use std::time::Instant;
fn op(adapter: &str, action: &str, state: Option<&Value>, extra: Value) -> Value {
    let mut v = json!({"op":"mls","adapter":adapter,"action":action});
    if let Some(s) = state {
        v["state"] = s.clone();
    }
    for (k, value) in extra.as_object().unwrap() {
        v[k] = value.clone();
    }
    request(&v).unwrap()
}
fn main() {
    let mut results = vec![];
    for adapter in ["openmls", "mls-rs"] {
        let a = op(adapter, "new", None, json!({"identity":"alice:bench"}));
        let b = op(adapter, "new", None, json!({"identity":"bob:bench"}));
        let a = op(
            adapter,
            "create",
            Some(&a["state"]),
            json!({"group_id":"benchmark-group"}),
        );
        let mut a = op(
            adapter,
            "add",
            Some(&a["state"]),
            json!({"key_package":b["key_package"]}),
        );
        let mut b = op(
            adapter,
            "join",
            Some(&b["state"]),
            json!({"message":a["welcome"],"group_id":"benchmark-group"}),
        );
        let mut send = vec![];
        let mut receive = vec![];
        let mut message_bytes = 0;
        for _ in 0..250 {
            let now = Instant::now();
            a = op(
                adapter,
                "send",
                Some(&a["state"]),
                json!({"plaintext":"c29jaWFsaHViIGJlbmNobWFyaw=="}),
            );
            send.push(now.elapsed().as_micros() as u64);
            message_bytes = a["message"].as_str().unwrap().len();
            let now = Instant::now();
            b = op(
                adapter,
                "receive",
                Some(&b["state"]),
                json!({"message":a["message"]}),
            );
            receive.push(now.elapsed().as_micros() as u64);
            assert_eq!(b["plaintext"], "c29jaWFsaHViIGJlbmNobWFyaw==");
        }
        send.sort();
        receive.sort();
        results.push(json!({"adapter":adapter,"samples":250,"send_us":{"p50":send[124],"p95":send[237],"p99":send[247]},"receive_us":{"p50":receive[124],"p95":receive[237],"p99":receive[247]},"message_base64_bytes":message_bytes,"sender_snapshot_json_bytes":serde_json::to_vec(&a["state"]).unwrap().len(),"receiver_snapshot_json_bytes":serde_json::to_vec(&b["state"]).unwrap().len()}));
    }
    println!("{}",serde_json::to_string_pretty(&json!({"environment":format!("{}-{}",std::env::consts::ARCH,std::env::consts::OS),"build":"release","workload":"two members, 250 short messages, fresh provider reload and JSON snapshot per operation; no subprocess or API overhead","results":results})).unwrap());
}
