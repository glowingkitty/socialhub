//! Multi-device encrypted contact sync, driven through the real CLI binary on two or three
//! devices (each with its own encrypted journal), plus SDK-level failure cases: lost responses,
//! rollback/replay, pruned tombstones and server-side reference checks.
//! Build the CLI first: scripts/cargo.sh build --locked -p socialhub-cli.
mod common;
use common::*;
use serde_json::{json, Value};
use std::{
    io::Write,
    path::{Path, PathBuf},
    process::{Command, Output, Stdio},
};

const NEW_PASSWORD: &str = "a brand new recovered password 2026";

struct Cli {
    binary: PathBuf,
    journal: PathBuf,
    api: String,
}
impl Cli {
    fn new(system: &System, name: &str) -> Self {
        let binary = std::env::var_os("SOCIALHUB_TEST_CLI")
            .map(PathBuf::from)
            .unwrap_or_else(|| {
                let exe = std::env::current_exe().unwrap();
                exe.parent()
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
            api: system.base.clone(),
        }
    }
    fn invoke(&self, arguments: &[&str], input: &[&str]) -> Output {
        let mut child = Command::new(&self.binary)
            .args(arguments)
            .env("SOCIALHUB_SESSION", &self.journal)
            // The API URL comes from the environment, not a hard-coded default.
            .env("SOCIALHUB_API_URL", &self.api)
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::piped())
            .spawn()
            .unwrap();
        let mut stdin = child.stdin.take().unwrap();
        for line in input {
            writeln!(stdin, "{line}").unwrap();
        }
        drop(stdin);
        let output = child.wait_with_output().unwrap();
        for secret in [PASSWORD, NEW_PASSWORD] {
            assert!(!String::from_utf8_lossy(&output.stdout).contains(secret));
            assert!(!String::from_utf8_lossy(&output.stderr).contains(secret));
        }
        output
    }
    fn run_with(&self, arguments: &[&str], input: &[&str]) -> Value {
        let output = self.invoke(arguments, input);
        assert!(
            output.status.success(),
            "CLI {arguments:?} failed: {}",
            String::from_utf8_lossy(&output.stderr)
        );
        serde_json::from_slice(&output.stdout).unwrap()
    }
    fn run(&self, arguments: &[&str]) -> Value {
        self.run_with(arguments, &[PASSWORD])
    }
    fn fails(&self, arguments: &[&str], input: &[&str]) -> String {
        let output = self.invoke(arguments, input);
        assert!(
            !output.status.success(),
            "CLI {arguments:?} unexpectedly succeeded"
        );
        String::from_utf8_lossy(&output.stderr).into_owned()
    }
    fn signup(&self, system: &System, username: &str) -> Value {
        let address = email(system, username);
        let verification = self.run_with(&["email-code", &address], &[]);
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
        let account = self.run_with(
            &["signup", &address, username, &verification_id],
            &[PASSWORD, PASSWORD, &code],
        );
        std::fs::remove_file(mailbox).unwrap();
        account
    }
    fn login(&self, address: &str) -> Value {
        self.run_with(&["login", address], &[PASSWORD])
    }
    fn contacts(&self) -> Vec<Value> {
        self.run(&["contacts"]).as_array().unwrap().clone()
    }
}
fn photo(seed: u8) -> Vec<u8> {
    let mut bytes = vec![0xFF, 0xD8, 0xFF, 0xE0];
    bytes.extend((0..20_000u32).map(|i| (i as u8).wrapping_mul(31).wrapping_add(seed)));
    bytes
}
fn write(path: &Path, data: &[u8]) -> String {
    std::fs::write(path, data).unwrap();
    path.to_str().unwrap().into()
}
fn assert_no_plaintext(system: &System, markers: &[&str]) {
    let rows = system.json("SELECT coalesce(json_agg(envelope),'[]'::json) FROM encrypted_records");
    for marker in markers {
        assert!(
            !rows.to_string().contains(marker),
            "server record leaks {marker}"
        );
    }
}

#[test]
fn cli_three_devices_sync_every_contact_field_photo_edit_and_delete() {
    let system = System::new();
    let phone = Cli::new(&system, "phone");
    let laptop = Cli::new(&system, "laptop");
    let tablet = Cli::new(&system, "tablet");
    let account = phone.signup(&system, "sync_owner");
    let address = email(&system, "sync_owner");
    assert_eq!(laptop.login(&address)["id"], account["id"]);
    assert_eq!(tablet.login(&address)["id"], account["id"]);

    // Every field of the web demo's contact model, kept out of argv through a JSON file.
    let fields = json!({
        "name": "Robin",
        "phone": "+49 151 2345678",
        "email": "robin@example.test",
        "notes": "Private note: likes long walks at the repair café",
        "relationship": "close_friend",
        "home_cities": [{"name":"Berlin, Germany","latitude":52.52,"longitude":13.405}, "Lisbon, Portugal"],
        "home_address": {"label":"Weserhang 21, 28199 Bremen","street":"Weserhang","housenumber":"21","city":"Bremen","country":"Germany","latitude":53.0712,"longitude":8.8121},
        "met": {"name":"xHain Hack & Makespace","city":"Berlin","country":"Germany","latitude":52.5132,"longitude":13.4537,"date":"2026-11-21"},
        "accounts": [
            "https://www.instagram.com/robin.sketches.demo?igsh=ZXhhbXBsZQ==",
            "https://t.me/robin_demo",
            "https://wa.me/4915123456789",
            {"platform":"signal","value":"robin.42"}
        ]
    });
    let json_file = write(
        &system.local_path("robin.json"),
        &serde_json::to_vec(&fields).unwrap(),
    );
    let first_photo = photo(1);
    let photo_path = write(&system.local_path("us.jpg"), &first_photo);
    let added = phone.run(&[
        "contacts",
        "add",
        "--json-file",
        &json_file,
        "--photo",
        &photo_path,
    ]);
    let robin = field(&added, "id");
    assert_eq!(added["sync"]["pending"], 0);

    // A fresh device restores everything, including the photo.
    let on_laptop = laptop.contacts();
    assert_eq!(on_laptop.len(), 1);
    let c = &on_laptop[0];
    assert_eq!(c["id"], robin);
    assert_eq!(c["name"], "Robin");
    assert_eq!(c["phone"], "+49 151 2345678");
    assert_eq!(c["relationship"], "close_friend");
    assert_eq!(c["home_cities"][0]["latitude"], 52.52);
    assert_eq!(c["home_cities"][1]["name"], "Lisbon, Portugal");
    assert_eq!(c["home_address"]["city"], "Bremen");
    assert_eq!(c["met"]["date"], "2026-11-21");
    assert_eq!(c["met"]["longitude"], 13.4537);
    assert_eq!(c["accounts"].as_array().unwrap().len(), 4);
    // Messenger priority: Signal → WhatsApp → Telegram → Instagram.
    assert_eq!(c["preferred_messenger"]["platform"], "signal");
    assert_eq!(c["photo"]["mime"], "image/jpeg");
    assert!(c["created_at"].as_str().unwrap().ends_with('Z'));
    let downloaded = system.local_path("laptop-photo.jpg");
    laptop.run(&[
        "contacts",
        "photo",
        &robin[..8],
        downloaded.to_str().unwrap(),
    ]);
    assert_eq!(std::fs::read(&downloaded).unwrap(), first_photo);

    // Edits on one device reach the others; prefixes resolve uniquely.
    laptop.run(&[
        "contacts",
        "edit",
        &robin[..6],
        "--met-date",
        "2026-11-20",
        "--relationship",
        "met",
        "--remove-account",
        c["accounts"][0]["id"].as_str().unwrap(),
    ]);
    let second_photo = photo(2);
    let second_path = write(&system.local_path("us-2.jpg"), &second_photo);
    tablet.run(&[
        "contacts",
        "edit",
        &robin,
        "--photo",
        &second_path,
        "--home-city",
        "Hamburg@53.55,9.99",
    ]);
    let on_phone = phone.run(&["contacts", "show", &robin]);
    assert_eq!(on_phone["sync"], "synced");
    phone.run(&["contacts", "sync"]);
    let on_phone = phone.run(&["contacts", "show", &robin]);
    assert_eq!(on_phone["met"]["date"], "2026-11-20");
    assert_eq!(on_phone["met"]["name"], "xHain Hack & Makespace");
    assert_eq!(on_phone["relationship"], "met");
    assert_eq!(on_phone["accounts"].as_array().unwrap().len(), 3);
    assert_eq!(
        on_phone["home_cities"],
        json!([{"name":"Hamburg","latitude":53.55,"longitude":9.99,"source":"typed"}])
    );
    let phone_copy = system.local_path("phone-photo.jpg");
    phone.run(&["contacts", "photo", &robin, phone_copy.to_str().unwrap()]);
    assert_eq!(std::fs::read(&phone_copy).unwrap(), second_photo);

    // Only ciphertext reaches the server; the replaced photo is collected by the worker.
    assert_no_plaintext(
        &system,
        &["Robin", "repair café", "Weserhang", "xHain", "robin_demo"],
    );
    let first_object = field(&added["contact"]["photo"], "object_id");
    let second_object = field(&on_phone["photo"], "object_id");
    let stored = system.object(&second_object);
    assert!(!stored
        .windows(second_photo.len().min(64))
        .any(|w| w == &second_photo[..64]));
    assert_eq!(
        system.count(&format!(
            "SELECT count(*) FROM encrypted_records WHERE '{second_object}'=ANY(object_refs)"
        )),
        1
    );
    system.sql("UPDATE attachments SET created_at=now()-interval '2 days'");
    system.maintain();
    assert_eq!(
        system.count(&format!(
            "SELECT count(*) FROM attachments WHERE id='{first_object}' AND status='expired'"
        )),
        1
    );
    assert_eq!(
        system.count(&format!(
            "SELECT count(*) FROM attachments WHERE id='{second_object}' AND status='ready'"
        )),
        1
    );

    // Deletion propagates and leaves a ciphertext-free tombstone.
    let other = phone.run(&[
        "contacts",
        "add",
        "--name",
        "Sam",
        "--account-typed",
        "whatsapp:+49 170 1234567",
    ]);
    phone.run(&["contacts", "delete", &robin]);
    let left: Vec<Value> = tablet.contacts();
    assert_eq!(left.len(), 1);
    assert_eq!(left[0]["id"], other["id"]);
    assert_eq!(left[0]["preferred_messenger"]["platform"], "whatsapp");
    assert_eq!(laptop.contacts().len(), 1);
    assert_eq!(system.count(&format!("SELECT count(*) FROM encrypted_records WHERE id='{robin}' AND deleted AND envelope IS NULL")), 1);
    system.maintain();
    assert_eq!(
        system.count(&format!(
            "SELECT count(*) FROM attachments WHERE id='{second_object}' AND status='expired'"
        )),
        1
    );
    assert!(laptop
        .fails(&["contacts", "show", &robin], &[PASSWORD])
        .contains("contact_not_found"));
}

#[test]
fn cli_offline_edits_merge_per_field_and_report_conflicts() {
    let system = System::new();
    let a = Cli::new(&system, "offline-a");
    let b = Cli::new(&system, "offline-b");
    a.signup(&system, "offline_owner");
    b.login(&email(&system, "offline_owner"));
    let robin = field(&a.run(&["contacts", "add", "--name", "Robin"]), "id");
    assert_eq!(b.contacts().len(), 1);

    // Different fields edited offline on two devices: both edits survive.
    let queued = a.run(&["--offline", "contacts", "edit", &robin, "--phone", "+49 1"]);
    assert_eq!(queued["sync"]["queued"], 1);
    assert_eq!(
        a.run(&["--offline", "contacts", "show", &robin])["sync"],
        "pending"
    );
    b.run(&[
        "--offline",
        "contacts",
        "edit",
        &robin,
        "--notes",
        "met twice",
    ]);
    assert!(a
        .fails(&["--offline", "me"], &[PASSWORD])
        .contains("contacts commands only"));
    assert_eq!(a.run(&["contacts", "sync"])["pushed"], 1);
    let merged = b.run(&["contacts", "sync"]);
    assert_eq!(merged["conflicts"], json!([]));
    a.run(&["contacts", "sync"]);
    for device in [&a, &b] {
        let c = device.run(&["contacts", "show", &robin]);
        assert_eq!(
            (c["phone"].as_str(), c["notes"].as_str()),
            (Some("+49 1"), Some("met twice"))
        );
    }

    // Same field: the later edit wins everywhere; the overwritten device is told.
    b.run(&[
        "--offline",
        "contacts",
        "edit",
        &robin,
        "--name",
        "Rob (older edit)",
    ]);
    std::thread::sleep(std::time::Duration::from_millis(20));
    a.run(&[
        "--offline",
        "contacts",
        "edit",
        &robin,
        "--name",
        "Robin Lee",
    ]);
    a.run(&["contacts", "sync"]);
    let lost = b.run(&["contacts", "sync"]);
    assert_eq!(lost["conflicts"][0]["kind"], "overwritten_by_newer_edit");
    assert_eq!(lost["conflicts"][0]["fields"], json!(["name"]));
    assert_eq!(b.run(&["contacts", "show", &robin])["name"], "Robin Lee");

    // An offline contact created on B, then delete-versus-edit: deletion wins.
    let sam = field(
        &b.run(&["--offline", "contacts", "add", "--name", "Sam"]),
        "id",
    );
    a.run(&["--offline", "contacts", "delete", &robin]);
    b.run(&[
        "--offline",
        "contacts",
        "edit",
        &robin,
        "--email",
        "late@example.test",
    ]);
    a.run(&["contacts", "sync"]);
    let result = b.run(&["contacts", "sync"]);
    assert_eq!(result["conflicts"][0]["kind"], "deleted_elsewhere");
    assert_eq!(result["conflicts"][0]["dropped_fields"], json!(["email"]));
    for device in [&a, &b] {
        let ids: Vec<Value> = device.contacts().iter().map(|c| c["id"].clone()).collect();
        assert_eq!(ids, vec![json!(sam)]);
    }
    // An offline device that never reconnects keeps its edits queued, encrypted, in the journal.
    b.run(&[
        "--offline",
        "contacts",
        "add",
        "--name",
        "Queued private friend",
    ]);
    let raw = std::fs::read_to_string(&b.journal).unwrap();
    assert!(!raw.contains("Queued private friend"));
}

#[test]
fn cli_recovery_key_restores_account_after_forgotten_password() {
    let system = System::new();
    let old = Cli::new(&system, "recovery-old");
    old.signup(&system, "recovery_owner");
    let address = email(&system, "recovery_owner");
    old.run(&[
        "contacts",
        "add",
        "--name",
        "Recovered friend",
        "--met-place",
        "Library",
        "--met-date",
        "2026-10-01",
    ]);
    assert_eq!(old.run(&["recovery-key", "status"])["recovery_key"], false);
    let key = field(&old.run(&["recovery-key", "create"]), "recovery_key");
    assert_eq!(key.len(), 64);
    assert_eq!(old.run(&["recovery-key", "status"])["recovery_key"], true);

    let wrong = Cli::new(&system, "recovery-wrong");
    let mut bad = key.clone().into_bytes();
    bad[0] = if bad[0] == b'A' { b'B' } else { b'A' };
    let error = wrong.fails(
        &["recover", &address],
        &[
            std::str::from_utf8(&bad).unwrap(),
            NEW_PASSWORD,
            NEW_PASSWORD,
        ],
    );
    assert!(error.contains("wrong_recovery_key"), "{error}");
    assert!(!wrong.journal.exists());

    // The password is forgotten: recover on a fresh device with the key and set a new one.
    let fresh = Cli::new(&system, "recovery-fresh");
    let typed = key.to_lowercase().replace('-', " ");
    let recovered = fresh.run_with(
        &["recover", &address],
        &[&typed, NEW_PASSWORD, NEW_PASSWORD],
    );
    assert_eq!(recovered["recovered"], true);
    let contacts = fresh.run_with(&["contacts"], &[NEW_PASSWORD]);
    assert_eq!(contacts[0]["name"], "Recovered friend");
    assert_eq!(contacts[0]["met"]["name"], "Library");
    // The old password no longer logs in; the new one does.
    assert!(!Cli::new(&system, "old-password")
        .invoke(&["login", &address], &[PASSWORD])
        .status
        .success());
    Cli::new(&system, "new-password").run_with(&["login", &address], &[NEW_PASSWORD]);
    // The old device notices the credential change instead of silently using stale keys.
    assert!(old
        .fails(&["me"], &[PASSWORD])
        .contains("credential_revision_changed"));
    // Removing the key disables recovery.
    fresh.run_with(&["recovery-key", "remove"], &[NEW_PASSWORD]);
    let again = Cli::new(&system, "recovery-again");
    assert!(again
        .fails(&["recover", &address], &[&key, NEW_PASSWORD, NEW_PASSWORD])
        .contains("no_recovery_key"));
    assert!(Cli::new(&system, "short")
        .fails(&["recover", &address], &[&key, "short", "short"])
        .contains("password_too_short"));
}

fn sdk_login(system: &System, name: &str) -> Sdk {
    let mut c = system.client();
    c.login(&email(system, name), PASSWORD).unwrap();
    c
}
fn named(name: &str) -> socialhub_client_core::contact_model::Edit {
    let mut e = socialhub_client_core::contact_model::Edit::default();
    e.fields.insert("name".into(), json!(name));
    e
}

#[test]
fn sdk_contact_sync_retries_rollback_pruning_and_reference_checks() {
    let system = System::new();
    let mut a = system.user("sdk_sync", false);
    let mut b = sdk_login(&system, "sdk_sync");
    let id = a.contact_edit(None, named("First"), None, false).unwrap();
    a.sync_contacts().unwrap();
    let first_envelope = system.json(&format!(
        "SELECT envelope FROM encrypted_records WHERE id='{id}'"
    ));

    // The server commits but the response is lost: the retry applies exactly once.
    a.contact_edit(Some(&id), named("Second"), None, false)
        .unwrap();
    a.transport.lose_response = Some(("PUT".into(), "/records/".into()));
    fail(a.sync_contacts(), "connection_lost_after_commit");
    assert_eq!(
        system.count(&format!(
            "SELECT revision::bigint FROM encrypted_records WHERE id='{id}'"
        )),
        2
    );
    let retried = a.sync_contacts().unwrap();
    assert_eq!(retried["pending"], 0);
    assert_eq!(
        system.count(&format!(
            "SELECT revision::bigint FROM encrypted_records WHERE id='{id}'"
        )),
        2
    );
    assert_eq!(a.contact_show(&id).unwrap()["name"], "Second");
    // The same write id replays as success instead of a conflict.
    let replay = put(&mut a, &format!("/records/{id}"), json!({"purpose":"contact","expected_revision":1,"envelope":first_envelope,"write_id":system.json(&format!("SELECT to_json(write_id) FROM encrypted_records WHERE id='{id}'"))})).unwrap();
    assert_eq!(replay["replayed"], true);
    b.sync_contacts().unwrap();
    assert_eq!(b.contact_show(&id).unwrap()["name"], "Second");
    let second_envelope = system.json(&format!(
        "SELECT envelope FROM encrypted_records WHERE id='{id}'"
    ));

    // A server replaying an older revision is detected, not silently accepted.
    system.sql(&format!("UPDATE record_sync SET seq=seq+1; UPDATE encrypted_records SET revision=1, envelope='{first_envelope}', seq=(SELECT seq FROM record_sync) WHERE id='{id}'"));
    fail(b.sync_contacts(), "rollback_detected");
    system.sql(&format!(
        "UPDATE encrypted_records SET revision=3 WHERE id='{id}'"
    ));
    fail(b.sync_contacts(), "record_integrity_failed");
    // Restoring the genuine latest revision heals every device.
    system.sql(&format!(
        "UPDATE encrypted_records SET revision=2, envelope='{second_envelope}' WHERE id='{id}'"
    ));
    b.sync_contacts().unwrap();

    // Pruned tombstones force a full resync, which still removes the deleted contact.
    let mut c = sdk_login(&system, "sdk_sync");
    let kept = a.contact_edit(None, named("Kept"), None, false).unwrap();
    a.sync_contacts().unwrap();
    c.sync_contacts().unwrap();
    a.contact_delete(&kept).unwrap();
    a.sync_contacts().unwrap();
    system.sql("UPDATE encrypted_records SET updated_at=now()-interval '400 days' WHERE deleted");
    assert_eq!(system.maintain()["pruned_tombstones"], 1);
    c.sync_contacts().unwrap();
    fail(c.contact_show(&kept), "contact_not_found");

    // Server checks: no writes to tombstones, no references to another account's objects.
    let tombstone = a.contact_edit(None, named("Gone"), None, false).unwrap();
    a.sync_contacts().unwrap();
    delete(&mut a, &format!("/records/{tombstone}")).unwrap();
    assert_eq!(
        delete(&mut a, &format!("/records/{tombstone}")).unwrap()["replayed"],
        true
    );
    fail(
        put(
            &mut a,
            &format!("/records/{tombstone}"),
            json!({"purpose":"contact","expected_revision":2,"envelope":first_envelope}),
        ),
        "410: record_deleted",
    );
    let mut eve = system.user("sdk_eve", false);
    let photo_id = eve
        .contact_edit(None, named("Eve's"), Some(&photo(7)), false)
        .unwrap();
    eve.sync_contacts().unwrap();
    let foreign = field(&eve.contact_show(&photo_id).unwrap()["photo"], "object_id");
    fail(
        put(
            &mut a,
            &format!("/records/{}", socialhub_client_core::uid()),
            json!({"purpose":"contact","expected_revision":0,"envelope":first_envelope,"object_refs":[foreign]}),
        ),
        "invalid_object_ref",
    );
    fail(
        a.call(
            "GET",
            "/records/changes",
            None,
            [("after".to_string(), "999999".to_string())].into(),
        ),
        "cursor_ahead_of_server",
    );
    assert!(eve.contacts_list().unwrap().as_array().unwrap().len() == 1);
    assert_eq!(a.records("contact").unwrap().as_array().unwrap().len(), 1);
}
