//! Private Linux ↔ Apple MLS fixture tooling. Console output never contains live state.
use anyhow::{bail, ensure, Context, Result};
use serde_json::{json, Value};
use std::{
    collections::BTreeSet,
    fs::OpenOptions,
    io::Write,
    path::Path,
    process::{Command, Stdio},
};

fn call(binary: &Path, request: Value) -> Result<Value> {
    let mut child = Command::new(binary)
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .context("unable to run crypto binary")?;
    child
        .stdin
        .take()
        .context("crypto stdin unavailable")?
        .write_all(&serde_json::to_vec(&request)?)?;
    let output = child.wait_with_output()?;
    // Child diagnostics may contain sensitive state. Report only a stable category.
    ensure!(output.status.success(), "crypto operation failed");
    serde_json::from_slice(&output.stdout)
        .map_err(|_| anyhow::anyhow!("crypto operation returned invalid JSON"))
}
fn mls(
    call: &mut impl FnMut(Value) -> Result<Value>,
    adapter: &str,
    action: &str,
    mut fields: Value,
) -> Result<Value> {
    let object = fields.as_object_mut().context("invalid MLS request")?;
    object.insert("op".into(), json!("mls"));
    object.insert("adapter".into(), json!(adapter));
    object.insert("action".into(), json!(action));
    call(fields)
}
fn generate(call: &mut impl FnMut(Value) -> Result<Value>) -> Result<Value> {
    let mut cases = vec![];
    for adapter in ["openmls", "mls-rs"] {
        let alice = mls(call, adapter, "new", json!({"identity":"alice:linux-cli"}))?;
        let bob = mls(call, adapter, "new", json!({"identity":"bob:apple-swift"}))?;
        let alice = mls(
            call,
            adapter,
            "create",
            json!({"state":alice["state"],"group_id":format!("apple-{adapter}")}),
        )?;
        let added = mls(
            call,
            adapter,
            "add",
            json!({"state":alice["state"],"key_package":bob["key_package"]}),
        )?;
        let joined = mls(
            call,
            adapter,
            "join",
            json!({"state":bob["state"],"message":added["welcome"]}),
        )?;
        let sent = mls(
            call,
            adapter,
            "send",
            json!({"state":added["state"],"plaintext":"aGVsbG8gZnJvbSBsaW51eA=="}),
        )?;
        cases.push(json!({"adapter":adapter,"alice_state":sent["state"],"bob_state":joined["state"],"message":sent["message"],"expected_plaintext":"aGVsbG8gZnJvbSBsaW51eA=="}));
    }
    Ok(json!({"cases":cases}))
}
fn write_private(path: &Path, payload: &Value) -> Result<()> {
    #[cfg(not(unix))]
    bail!("private fixture generation requires Unix file permissions");
    #[cfg(unix)]
    {
        use std::os::unix::fs::OpenOptionsExt;
        let mut file = OpenOptions::new()
            .write(true)
            .create_new(true)
            .mode(0o600)
            .open(path)
            .context("unable to create new private fixture")?;
        file.write_all(&serde_json::to_vec(payload)?)?;
        file.sync_all()?;
        Ok(())
    }
}
fn verify(
    call: &mut impl FnMut(Value) -> Result<Value>,
    fixture: &Value,
    reply: &Value,
) -> Result<Vec<String>> {
    let cases = fixture["cases"]
        .as_array()
        .context("invalid fixture cases")?;
    let replies = reply["cases"].as_object().context("invalid reply cases")?;
    let expected: BTreeSet<_> = cases
        .iter()
        .map(|c| c["adapter"].as_str().context("invalid adapter"))
        .collect::<Result<_>>()?;
    ensure!(expected.len() == cases.len(), "duplicate fixture adapter");
    ensure!(
        expected == replies.keys().map(String::as_str).collect(),
        "reply adapter set differs from fixture"
    );
    let mut passed = vec![];
    for item in cases {
        let adapter = item["adapter"].as_str().context("invalid adapter")?;
        let received = mls(
            call,
            adapter,
            "receive",
            json!({"state":item["alice_state"],"message":replies[adapter]}),
        )?;
        ensure!(
            received["plaintext"] == "aGVsbG8gZnJvbSBhcHBsZQ==",
            "native Apple reply plaintext mismatch for {adapter}"
        );
        passed.push(adapter.into());
    }
    Ok(passed)
}
fn read(path: &Path) -> Result<Value> {
    serde_json::from_slice(&std::fs::read(path).context("unable to read fixture file")?)
        .map_err(|_| anyhow::anyhow!("invalid fixture JSON"))
}
fn run() -> Result<()> {
    let args: Vec<_> = std::env::args_os().skip(1).collect();
    match args.first().and_then(|s| s.to_str()) {
        Some("generate") if args.len() == 3 => {
            let binary = Path::new(&args[1]);
            let payload = generate(&mut |request| call(binary, request))?;
            write_private(Path::new(&args[2]), &payload)?;
            println!("Generated private test fixture for both MLS adapters");
        }
        Some("verify") if args.len() == 4 => {
            let fixture = read(Path::new(&args[2]))?;
            let reply = read(Path::new(&args[3]))?;
            let passed = verify(&mut |request| call(Path::new(&args[1]), request), &fixture, &reply)?;
            for adapter in passed {
                println!("PASS {adapter}: native Apple reply decrypted by Linux CLI");
            }
        }
        _ => bail!("usage: apple_fixture generate CRYPTO_BINARY FIXTURE | verify CRYPTO_BINARY FIXTURE APPLE_REPLY"),
    }
    Ok(())
}
fn main() {
    if let Err(error) = run() {
        eprintln!("{error}");
        std::process::exit(1)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn both_adapters_preserve_apple_wire_and_expected_plaintexts() -> Result<()> {
        let binary = std::env::var_os("SOCIALHUB_APPLE_CRYPTO_BINARY");
        let mut crypto = |request: Value| match &binary {
            Some(binary) => call(Path::new(binary), request),
            None => socialhub_crypto::request(&request),
        };
        let fixture = generate(&mut crypto)?;
        let mut replies = serde_json::Map::new();
        for item in fixture["cases"].as_array().unwrap() {
            let a = item["adapter"].as_str().unwrap();
            let received = mls(
                &mut crypto,
                a,
                "receive",
                json!({"state":item["bob_state"],"message":item["message"]}),
            )?;
            ensure!(
                received["plaintext"] == item["expected_plaintext"],
                "Linux plaintext mismatch"
            );
            let sent = mls(
                &mut crypto,
                a,
                "send",
                json!({"state":received["state"],"plaintext":"aGVsbG8gZnJvbSBhcHBsZQ=="}),
            )?;
            replies.insert(a.into(), sent["message"].clone());
        }
        let reply = json!({"cases":replies});
        ensure!(
            verify(&mut crypto, &fixture, &reply)?.len() == 2,
            "both adapters required"
        );
        let mut missing = reply.clone();
        missing["cases"].as_object_mut().unwrap().remove("openmls");
        assert!(verify(&mut crypto, &fixture, &missing).is_err());
        let wrong = verify(&mut |_| Ok(json!({"plaintext":"wrong"})), &fixture, &reply);
        assert!(wrong.is_err());
        Ok(())
    }
    #[test]
    #[cfg(unix)]
    fn fixture_is_private_and_cannot_overwrite_existing_file() -> Result<()> {
        use std::os::unix::fs::PermissionsExt;
        let dir = tempfile::tempdir()?;
        let path = dir.path().join("fixture.json");
        let value = json!({"cases":[]});
        write_private(&path, &value)?;
        ensure!(
            std::fs::metadata(&path)?.permissions().mode() & 0o777 == 0o600,
            "fixture permissions must be0600"
        );
        assert!(write_private(&path, &json!({"overwritten":true})).is_err());
        ensure!(read(&path)? == value, "existing fixture was overwritten");
        Ok(())
    }
}
