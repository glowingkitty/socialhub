//! Real executable journeys: every invocation reopens an encrypted device journal.
//! Build the CLI first: scripts/cargo.sh build --locked -p socialhub-cli.
mod common;
use common::*;
use serde_json::{json, Value};
use std::{
    io::Write,
    path::{Path, PathBuf},
    process::{Command, Output, Stdio},
};

const CHANGED_PASSWORD: &str = "changed private journal password 2026";

struct Cli {
    binary: PathBuf,
    journal: PathBuf,
}
impl Cli {
    fn new(system: &System, name: &str) -> Self {
        let binary = std::env::var_os("SOCIALHUB_TEST_CLI")
            .map(PathBuf::from)
            .unwrap_or_else(|| {
                std::env::current_exe()
                    .unwrap()
                    .parent()
                    .unwrap()
                    .parent()
                    .unwrap()
                    .join(format!("socialhub{}", std::env::consts::EXE_SUFFIX))
            });
        assert!(
            binary.is_file(),
            "Build CLI first: scripts/cargo.sh build --locked -p socialhub-cli"
        );
        Self {
            binary,
            journal: system.local_path(&format!("{name}.json")),
        }
    }
    fn invoke(&self, arguments: &[&str], private_input: &[&str]) -> Output {
        let mut child = Command::new(&self.binary)
            .args(arguments)
            .env("SOCIALHUB_SESSION", &self.journal)
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::piped())
            .spawn()
            .unwrap();
        let mut input = child.stdin.take().unwrap();
        for secret in private_input {
            writeln!(input, "{secret}").unwrap();
        }
        drop(input);
        let output = child.wait_with_output().unwrap();
        for secret in [PASSWORD, CHANGED_PASSWORD] {
            assert!(
                !String::from_utf8_lossy(&output.stdout).contains(secret),
                "Secret exposed on stdout"
            );
            assert!(
                !String::from_utf8_lossy(&output.stderr).contains(secret),
                "Secret exposed on stderr"
            );
        }
        output
    }
    fn run_raw(&self, arguments: &[&str], private_input: &[&str]) -> String {
        let output = self.invoke(arguments, private_input);
        assert!(
            output.status.success(),
            "CLI {arguments:?} failed: {}",
            String::from_utf8_lossy(&output.stderr)
        );
        String::from_utf8(output.stdout).unwrap()
    }
    fn run(&self, arguments: &[&str], private_input: &[&str]) -> Value {
        serde_json::from_str(&self.run_raw(arguments, private_input)).unwrap()
    }
    fn authenticated(&self, arguments: &[&str]) -> Value {
        self.run(arguments, &[PASSWORD])
    }
    fn signup(&self, system: &System, username: &str) -> Value {
        let email = format!("{username}-{}@example.test", system.schema);
        let verification = self.run(&["email-code", &email, "--api-url", &system.base], &[]);
        let verification_id = field(&verification, "verification_id");
        let mailbox = [
            PathBuf::from(".local/development-mailbox"),
            PathBuf::from("../../.local/development-mailbox"),
        ]
        .into_iter()
        .map(|p| p.join(&verification_id))
        .find(|p| p.is_file())
        .unwrap();
        let code = field(&read_json(&mailbox), "code");
        let account = self.run(
            &[
                "signup",
                &email,
                username,
                &verification_id,
                "--api-url",
                &system.base,
            ],
            &[PASSWORD, PASSWORD, &code],
        );
        std::fs::remove_file(mailbox).unwrap();
        assert!(self.journal.is_file());
        account
    }
    /// `login`/`recover` on a new device with a fresh email code, then `input`.
    fn with_code(&self, system: &System, command: &str, email: &str, input: &[&str]) -> Output {
        let verification = self.run(&["email-code", email, "--api-url", &system.base], &[]);
        let id = field(&verification, "verification_id");
        let code = mailbox_code(&id);
        let mut all = vec![code.as_str()];
        all.extend_from_slice(input);
        self.invoke(
            &[
                command,
                email,
                "--verification-id",
                &id,
                "--api-url",
                &system.base,
            ],
            &all,
        )
    }
}
fn assert_journal_private(path: &Path, plaintexts: &[&str]) {
    let raw = std::fs::read_to_string(path).unwrap();
    for secret in [PASSWORD, CHANGED_PASSWORD]
        .into_iter()
        .chain(plaintexts.iter().copied())
    {
        assert!(!raw.contains(secret), "Journal contains private plaintext");
    }
    let record: Value = serde_json::from_str(&raw).unwrap();
    assert_eq!(record["v"], 1);
    assert!(record["envelope"]["ciphertext"].is_string());
    assert!(record.get("state").is_none());
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        assert_eq!(
            std::fs::metadata(path).unwrap().permissions().mode() & 0o777,
            0o600
        );
    }
}

#[test]
fn cli_accounts_contacts_connections_posts_chat_files_and_history() {
    let system = System::new();
    system.seed_space();
    let alice = Cli::new(&system, "alice");
    let bob = Cli::new(&system, "bob");
    let alice_account = alice.signup(&system, "cli_alice");
    let bob_account = bob.signup(&system, "cli_bob");
    let alice_id = id(&alice_account);
    let bob_id = id(&bob_account);
    assert_ne!(alice_account["device_id"], bob_account["device_id"]);
    assert_eq!(
        alice.authenticated(&["me"])["device_id"],
        alice_account["device_id"]
    );
    // A new invocation must preserve the live device; explicit new login uses a different journal.
    let alice_email = format!("cli_alice-{}@example.test", system.schema);
    let fresh = Cli::new(&system, "alice-fresh");
    let out = fresh.with_code(&system, "login", &alice_email, &[PASSWORD]);
    assert!(
        out.status.success(),
        "{}",
        String::from_utf8_lossy(&out.stderr)
    );
    let fresh_account: Value = serde_json::from_slice(&out.stdout).unwrap();
    assert_eq!(fresh_account["id"], alice_account["id"]);
    assert_ne!(fresh_account["device_id"], alice_account["device_id"]);
    let overwrite = alice.invoke(&["login", &alice_email, "--api-url", &system.base], &[]);
    assert!(!overwrite.status.success());
    assert!(String::from_utf8_lossy(&overwrite.stderr).contains("preserve existing device state"));

    alice.authenticated(&["add-contact", "Private CLI friend", "--phone", "+491234567"]);
    let json_contacts = system.local_path("contacts.json");
    std::fs::write(
        &json_contacts,
        br#"[{"name":"JSON imported friend","emails":["private@example.test"]}]"#,
    )
    .unwrap();
    let vcard = system.local_path("contacts.vcf");
    std::fs::write(&vcard, "BEGIN:VCARD\r\nVERSION:3.0\r\nFN:VCard private friend\r\nTEL;TYPE=CELL:+49000123\r\nEMAIL:vcard@example.test\r\nEND:VCARD\r\n").unwrap();
    assert_eq!(
        alice.authenticated(&["import-contacts", json_contacts.to_str().unwrap()])["imported"],
        1
    );
    assert_eq!(
        alice.authenticated(&["import-contacts", vcard.to_str().unwrap()])["imported"],
        1
    );
    alice.authenticated(&[
        "import-signal",
        "https://signal.me/#eu/opaque-private-token",
        "Signal private friend",
    ]);
    let contacts = alice.authenticated(&["contacts"]);
    assert_eq!(contacts.as_array().unwrap().len(), 4);
    let exported_contacts = system.local_path("contacts-export.json");
    std::fs::write(&exported_contacts, serde_json::to_vec(&contacts).unwrap()).unwrap();
    assert!(contacts
        .as_array()
        .unwrap()
        .iter()
        .any(|c| c["phone"] == "+49000123" && c["email"] == "vcard@example.test"));
    let signal = contacts
        .as_array()
        .unwrap()
        .iter()
        .find(|c| c["name"] == "Signal private friend")
        .unwrap();
    assert_eq!(signal["preferred_messenger"]["platform"], "signal");
    assert_eq!(signal["accounts"][0]["kind"], "username-link");
    assert_eq!(fresh.authenticated(&["contacts"]), contacts);
    assert_eq!(bob.authenticated(&["contacts"]), json!([]));
    alice.authenticated(&["development-entitlement"]);
    bob.authenticated(&["development-entitlement"]);
    assert_eq!(
        alice.authenticated(&["people", "--query", "cli_bob"])["people"][0]["id"],
        bob_account["id"]
    );
    let verified = alice.authenticated(&["verify-connection", &bob_id]);
    let code = bob.run_raw(&["connection-code", "--once"], &[PASSWORD]);
    let token = code_token(&code);
    let token = token.as_str();
    // Made on Bob's device (docs/specs/offline-qr.md): it names nobody in clear and
    // commits to the fingerprint Alice verified.
    assert!(
        token.starts_with("v2.") && !token.contains(&bob_id),
        "{token}"
    );
    assert!(socialhub_crypto::qr::parse(token)
        .unwrap()
        .commits_to(&field(&verified, "fingerprint")));
    assert!(code.lines().filter(|l| l.contains('█')).count() > 20);
    let requested = alice.authenticated(&["scan-connection-code", token]);
    let request_id = id(&requested);
    assert_eq!(
        bob.authenticated(&["requests"])["requests"][0]["id"],
        requested["id"]
    );
    bob.authenticated(&["accept", &request_id]);
    alice.authenticated(&["share-keys"]);
    assert_eq!(
        alice.authenticated(&["post", "CLI public post"])["status"],
        "development_fixture"
    );
    let private_post = alice.authenticated(&["post", "CLI private post", "--audience", "met"]);
    assert_eq!(private_post["status"], "published");
    let feed = bob.authenticated(&["feed"]);
    assert!(feed
        .as_array()
        .unwrap()
        .iter()
        .any(|p| p["body"]["text"] == "CLI private post"));
    let private_post_id = id(&private_post);
    bob.authenticated(&[
        "post",
        "CLI private reply",
        "--audience",
        "met",
        "--parent",
        &private_post_id,
    ]);
    assert_eq!(
        alice.authenticated(&["replies", &private_post_id])[0]["body"]["text"],
        "CLI private reply"
    );

    // Login above publishes another Alice package; Bob's own device still has separate live state.
    let chat = alice.authenticated(&["chat-create", &bob_id]);
    let chat_id = id(&chat);
    assert_eq!(
        bob.authenticated(&["chat-sync", &chat_id])["live_state"],
        "ready"
    );
    alice.authenticated(&["chat-send", &chat_id, "CLI encrypted message one"]);
    bob.authenticated(&["chat-send", &chat_id, "CLI encrypted message two"]);
    assert_eq!(
        alice.authenticated(&["chat-history", &chat_id])[1]["body"]["text"],
        "CLI encrypted message two"
    );
    assert_eq!(
        bob.authenticated(&["chat-history", &chat_id])[0]["body"]["text"],
        "CLI encrypted message one"
    );
    let input_file = system.local_path("private-file.txt");
    let file_bytes = b"private attachment contents from CLI\0\xff";
    std::fs::write(&input_file, file_bytes).unwrap();
    alice.authenticated(&["send-file", &chat_id, input_file.to_str().unwrap()]);
    let history = bob.authenticated(&["chat-history", &chat_id]);
    let message_id = id(history.as_array().unwrap().last().unwrap());
    let downloaded = system.local_path("downloaded.bin");
    bob.authenticated(&[
        "download-file",
        &chat_id,
        &message_id,
        downloaded.to_str().unwrap(),
    ]);
    assert_eq!(std::fs::read(&downloaded).unwrap(), file_bytes);
    assert!(!bob
        .invoke(
            &[
                "download-file",
                &chat_id,
                &message_id,
                downloaded.to_str().unwrap()
            ],
            &[PASSWORD]
        )
        .status
        .success());

    let transfer = alice.authenticated(&["history-export", &chat_id]);
    assert!(!transfer.to_string().contains("CLI encrypted message one"));
    let transfer_file = system.local_path("encrypted-history.json");
    std::fs::write(&transfer_file, serde_json::to_vec(&transfer).unwrap()).unwrap();
    assert_eq!(
        fresh.authenticated(&["history-import", transfer_file.to_str().unwrap()])
            ["imported_messages"],
        3
    );
    assert_eq!(
        fresh.authenticated(&["chat-history", &chat_id])[0]["body"]["text"],
        "CLI encrypted message one"
    );
    assert_eq!(
        fresh.authenticated(&["chat-sync", &chat_id])["live_state"],
        "device_enrollment_pending"
    );
    assert_eq!(alice.authenticated(&["retry"]), Value::Null);
    let start = chrono::Utc::now() + chrono::Duration::days(30);
    let (starts, ends) = (
        start.to_rfc3339(),
        (start + chrono::Duration::hours(1)).to_rfc3339(),
    );
    // An address is required for an event (or --online-url).
    let refused = alice.invoke(&["event-create", "CLI event", &starts, &ends], &[PASSWORD]);
    assert!(!refused.status.success());
    assert!(String::from_utf8_lossy(&refused.stderr).contains("address_required"));
    let event = alice.authenticated(&[
        "event-create",
        "CLI event",
        &starts,
        &ends,
        "--description",
        "Meet at noon",
        "--address",
        "Alexanderplatz, Berlin",
        "--space",
        SPACE,
    ]);
    let event_id = id(&event);
    assert!(bob
        .authenticated(&["events"])
        .as_array()
        .unwrap()
        .iter()
        .any(
            |e| e["id"] == event["id"] && e["item"]["place"]["address"] == "Alexanderplatz, Berlin"
        ));
    bob.authenticated(&["event-join", &event_id]);
    assert_eq!(
        alice.authenticated(&["event-attendees", &event_id])[0]["status"],
        "going"
    );
    assert_journal_private(
        &alice.journal,
        &[
            "Private CLI friend",
            "CLI private post",
            "CLI encrypted message one",
            "CLI encrypted message two",
            "private attachment contents",
        ],
    );
    assert_journal_private(
        &bob.journal,
        &["CLI encrypted message one", "CLI encrypted message two"],
    );
    assert_journal_private(
        &fresh.journal,
        &["Private CLI friend", "CLI encrypted message one"],
    );
    let records_by_purpose = system.json(
        "SELECT json_object_agg(purpose, n) FROM (
            SELECT purpose, count(*) AS n FROM encrypted_records GROUP BY purpose
        ) counts",
    );
    assert_eq!(records_by_purpose, json!({"contact": 4, "preferences": 1}));
    let persisted = system.json("SELECT envelope FROM encrypted_records LIMIT 1");
    assert!(!persisted.to_string().contains("Private CLI friend"));
    assert_ne!(alice_id, bob_id);
}

#[test]
fn cli_password_change_preserves_contacts_and_existing_device() {
    let system = System::new();
    let owner = Cli::new(&system, "password-owner");
    let account = owner.signup(&system, "cli_password");
    owner.authenticated(&["add-contact", "Password retained contact"]);
    owner.run(
        &["change-password"],
        &[PASSWORD, CHANGED_PASSWORD, CHANGED_PASSWORD],
    );
    let reopened = owner.run(&["me"], &[CHANGED_PASSWORD]);
    assert_eq!(reopened["device_id"], account["device_id"]);
    assert_eq!(
        owner.run(&["contacts"], &[CHANGED_PASSWORD])[0]["name"],
        "Password retained contact"
    );
    assert!(!owner.invoke(&["me"], &[PASSWORD]).status.success());
    let new_device = Cli::new(&system, "password-new-device");
    let email = format!("cli_password-{}@example.test", system.schema);
    assert!(!new_device
        .with_code(&system, "login", &email, &[PASSWORD])
        .status
        .success());
    assert!(!new_device.journal.exists());
    let out = new_device.with_code(&system, "login", &email, &[CHANGED_PASSWORD]);
    assert!(
        out.status.success(),
        "{}",
        String::from_utf8_lossy(&out.stderr)
    );
    let recovered: Value = serde_json::from_slice(&out.stdout).unwrap();
    assert_eq!(recovered["id"], account["id"]);
    assert_ne!(recovered["device_id"], account["device_id"]);
    assert_eq!(
        new_device.run(&["contacts"], &[CHANGED_PASSWORD])[0]["name"],
        "Password retained contact"
    );
    assert_journal_private(&owner.journal, &["Password retained contact"]);
    assert_journal_private(&new_device.journal, &["Password retained contact"]);
}

#[test]
fn cli_pair_renders_real_qr_and_keeps_fresh_device_state() {
    use std::io::Read;
    let system = System::new();
    let mut approving = system.user("cli_pair_owner", false);
    approving
        .save_record(
            &json!({"name":"Paired private contact"}),
            "contact",
            None,
            0,
        )
        .unwrap();
    let paired = Cli::new(&system, "paired-device");
    let mut child = Command::new(&paired.binary)
        .args(["pair", "--api-url", &system.base])
        .env("SOCIALHUB_SESSION", &paired.journal)
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .unwrap();
    // Read exactly the first public URL line so QR output can continue through wait_with_output.
    let mut stdout = child.stdout.take().unwrap();
    let mut first_line = Vec::new();
    loop {
        let mut byte = [0];
        stdout.read_exact(&mut byte).unwrap();
        first_line.push(byte[0]);
        assert!(
            first_line.len() < 8192,
            "Pairing URL exceeded its expected bound"
        );
        if byte[0] == b'\n' {
            break;
        }
    }
    child.stdout = Some(stdout);
    let public_url = String::from_utf8(first_line).unwrap();
    let url = url::Url::parse(public_url.trim()).unwrap();
    let fields: std::collections::BTreeMap<String, String> =
        url::form_urlencoded::parse(url.fragment().unwrap().as_bytes())
            .into_owned()
            .collect();
    assert_eq!(fields["purpose"], "device-pair");
    // The link carries a commitment to the X-Wing pairing key; the code covers the full key
    // (looked up while the request is still open).
    assert!(fields["receiving_public_key"].starts_with("sha256:"));
    let expected = approving
        .pairing_code(&fields["pair_id"], &fields["receiving_public_key"])
        .unwrap();
    approving
        .approve_pairing(&fields["pair_id"], &fields["receiving_public_key"])
        .unwrap();
    let mut stdin = child.stdin.take().unwrap();
    writeln!(stdin, "{CHANGED_PASSWORD}\n{CHANGED_PASSWORD}").unwrap();
    drop(stdin);
    let output = child.wait_with_output().unwrap();
    assert!(
        output.status.success(),
        "Pair CLI failed: {}",
        String::from_utf8_lossy(&output.stderr)
    );
    let text = String::from_utf8(output.stdout).unwrap();
    assert!(text.lines().filter(|line| line.contains('█')).count() > 20);
    assert!(text.contains(&format!(
        "Match this code in the approving browser: {expected}"
    )));
    assert!(!text.contains(PASSWORD) && !text.contains(CHANGED_PASSWORD));
    let json_start = text.find("{\n").unwrap();
    let account: Value = serde_json::from_str(&text[json_start..]).unwrap();
    assert_eq!(account["id"], approving.account["id"]);
    assert_ne!(account["device_id"], approving.device_id);
    assert_eq!(
        paired.run(&["contacts"], &[CHANGED_PASSWORD])[0]["name"],
        "Paired private contact"
    );
    assert!(!paired.invoke(&["me"], &[PASSWORD]).status.success());
    let pair_id = &fields["pair_id"];
    assert_eq!(
        system.count(&format!(
            "SELECT COUNT(*) FROM device_pairs WHERE id='{pair_id}' AND claimed=true AND approved_packet IS NULL"
        )),
        1
    );
    assert_journal_private(&paired.journal, &["Paired private contact"]);
}

#[test]
fn cli_account_free_start_scan_accept_and_upgrade() {
    let system = System::configured(|settings| settings.anonymous_pow_bits = 0);
    let a = Cli::new(&system, "device_a");
    let b = Cli::new(&system, "device_b");
    let setup = a.invoke(
        &["start-anonymous", "--api-url", &system.base],
        &[PASSWORD, PASSWORD],
    );
    assert!(setup.status.success(), "{:?}", setup);
    assert!(String::from_utf8_lossy(&setup.stderr).contains("no backup or sync"));
    let before: Value = serde_json::from_slice(&setup.stdout).unwrap();
    let peer = b.run(
        &["start-anonymous", "--api-url", &system.base],
        &[PASSWORD, PASSWORD],
    );
    let code = b.run_raw(&["connection-code", "--once"], &[PASSWORD]);
    let token = code_token(&code);
    let token = token.as_str();
    let requested = a.authenticated(&["scan-connection-code", token]);
    assert_eq!(requested["state"], "pending");
    b.authenticated(&["accept", &id(&requested)]);
    let chat = a.authenticated(&["chat-create", &id(&peer)]);
    a.authenticated(&["chat-send", &id(&chat), "CLI anonymous chat"]);
    let history = b.authenticated(&["chat-history", &id(&chat)]);
    assert_eq!(history[0]["body"]["text"], "CLI anonymous chat");
    a.authenticated(&["add-contact", "Local contact"]);
    let address = email(&system, "cli_upgrade");
    let verification = a.run(&["email-code", &address, "--api-url", &system.base], &[]);
    let verification = field(&verification, "verification_id");
    let code = mailbox_code(&verification);
    let upgraded = a.run(
        &["upgrade-account", &address, "cli_upgrade", &verification],
        &[PASSWORD, &code],
    );
    assert_eq!(upgraded["id"], before["id"]);
    assert_eq!(a.authenticated(&["contacts"])[0]["name"], "Local contact");
    assert_eq!(
        a.authenticated(&["chat-history", &id(&chat)])[0]["body"]["text"],
        "CLI anonymous chat"
    );

    // Private data at rest: `logout` ends the session and leaves nothing of it on this device.
    let cache = a.journal.with_extension("media-cache");
    std::fs::create_dir_all(&cache).unwrap();
    let out = a.run(&["logout"], &[PASSWORD]);
    assert_eq!(out["signed_out"], "server_and_local");
    assert!(!a.journal.exists(), "journal left after logout");
    assert!(!cache.exists(), "media cache left after logout");
    // Without a journal the device is signed out; --local-only needs no password.
    let peer_out = b.run(&["logout", "--local-only"], &[]);
    assert_eq!(peer_out["signed_out"], "local");
    assert!(!b.journal.exists());
}

/// The connection-code token from `connection-code --once` output, whose last line is the
/// connect link (`…/connect#c=<token>&k=<profile key>`).
fn code_token(output: &str) -> String {
    let link = output.lines().last().unwrap();
    let fragment = link.split_once('#').map(|(_, f)| f).unwrap_or(link);
    url::form_urlencoded::parse(fragment.as_bytes())
        .find(|(k, _)| k == "c")
        .map(|(_, v)| v.into_owned())
        .unwrap_or_else(|| link.to_owned())
}
