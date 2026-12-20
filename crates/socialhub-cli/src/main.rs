//! Native encrypted SocialHub client. Passwords and verification codes are prompted privately.
use anyhow::{bail, ensure, Context, Result};
use clap::{Parser, Subcommand};
use serde_json::{json, Value};
use socialhub_client_core::{
    anonymous::NO_BACKUP,
    contact_model::{self, Edit},
    contacts, crypto, digest, identity_fields, links, media,
    native::{FileSource, NativeTransport, SessionStore},
    recovery, text, Client, Request,
};
use std::{
    collections::BTreeMap,
    io::{self, IsTerminal, Write},
    path::PathBuf,
    time::{Duration, Instant},
};

const LOCAL_API: &str = "http://localhost:8017";
/// The API URL is configurable: `--api-url` or `SOCIALHUB_API_URL` (no hard-coded domain).
fn default_api() -> String {
    std::env::var("SOCIALHUB_API_URL").unwrap_or_else(|_| LOCAL_API.into())
}
#[derive(Parser)]
#[command(name = "socialhub", about = "SocialHub encrypted client", version)]
struct Args {
    /// Work offline: contact edits are queued in the encrypted journal and synced later.
    #[arg(long, global = true)]
    offline: bool,
    #[command(subcommand)]
    command: Command,
}
#[derive(clap::Args, Default)]
struct ContactFields {
    /// First name (or the name you use for them).
    #[arg(long)]
    name: Option<String>,
    #[arg(long)]
    phone: Option<String>,
    #[arg(long)]
    email: Option<String>,
    #[arg(long)]
    notes: Option<String>,
    /// Read notes from a file instead of the command line.
    #[arg(long)]
    notes_file: Option<PathBuf>,
    /// met or close-friend
    #[arg(long)]
    relationship: Option<String>,
    /// A scanned or pasted link (Signal, WhatsApp, Telegram, Instagram or any link). Repeatable.
    #[arg(long = "account")]
    accounts: Vec<String>,
    /// A typed handle or number: signal:+49…, whatsapp:+49…, telegram:@name, instagram:@name.
    #[arg(long = "account-typed")]
    typed_accounts: Vec<String>,
    /// Remove a linked account by id (or unique prefix). Repeatable.
    #[arg(long = "remove-account")]
    remove_accounts: Vec<String>,
    /// Home city, optionally with coordinates: "Berlin, Germany@52.52,13.405". Repeatable;
    /// replaces the list.
    #[arg(long = "home-city")]
    home_cities: Vec<String>,
    #[arg(long)]
    clear_home_cities: bool,
    #[arg(long)]
    home_address: Option<String>,
    /// LAT,LON for the home address.
    #[arg(long)]
    home_address_coords: Option<String>,
    #[arg(long)]
    clear_home_address: bool,
    /// Where you met: place name.
    #[arg(long)]
    met_place: Option<String>,
    /// LAT,LON of the place where you met.
    #[arg(long)]
    met_coords: Option<String>,
    /// YYYY-MM-DD
    #[arg(long)]
    met_date: Option<String>,
    #[arg(long)]
    clear_met: bool,
    /// "Photo of you two" (JPEG/PNG/WebP/HEIC/GIF, at most 4 MiB). Encrypted before upload.
    #[arg(long)]
    photo: Option<PathBuf>,
    #[arg(long)]
    remove_photo: bool,
    /// Fields as JSON (same shape as `contacts show`), keeping private data out of argv.
    #[arg(long)]
    json_file: Option<PathBuf>,
}
#[derive(Subcommand)]
enum ContactsCommand {
    /// List contacts (syncs first unless --offline).
    List,
    Show {
        id: String,
    },
    Add {
        #[command(flatten)]
        fields: Box<ContactFields>,
    },
    Edit {
        id: String,
        #[command(flatten)]
        fields: Box<ContactFields>,
    },
    Delete {
        id: String,
    },
    /// Pull other devices' changes and push queued local edits.
    Sync,
    /// Decrypt the contact's photo into a new file.
    Photo {
        id: String,
        destination: PathBuf,
    },
    Import {
        path: PathBuf,
    },
    ImportSignal {
        link: String,
        name: String,
    },
}
#[derive(Subcommand)]
enum MediaCommand {
    /// Encrypt and send an image or video (up to 2 GiB) in a chat.
    Send {
        chat_id: String,
        path: PathBuf,
        /// A small preview/thumbnail (≤ 1 MiB) shown before the full file loads.
        #[arg(long)]
        preview: Option<PathBuf>,
    },
    /// Publish a private post with images/videos (`--audience met|close`).
    Post {
        text: String,
        #[arg(long, default_value = "met")]
        audience: String,
        #[arg(long = "file", required = true)]
        files: Vec<PathBuf>,
        /// Previews matched to --file by position.
        #[arg(long = "preview")]
        previews: Vec<PathBuf>,
    },
    /// Decrypt a chat media message to a new file; `--range OFFSET:LEN` reads only that part.
    Download {
        chat_id: String,
        message_id: String,
        destination: PathBuf,
        #[arg(long)]
        range: Option<String>,
        /// Save the preview instead of the file.
        #[arg(long)]
        preview: bool,
    },
    /// Decrypt media number INDEX of a post to a new file.
    PostDownload {
        post_id: String,
        index: usize,
        destination: PathBuf,
    },
    /// Finish interrupted or offline-queued uploads, then send/publish what was waiting on them.
    Resume,
}
#[derive(Subcommand)]
enum AuthenticatorCommand {
    Start,
    Confirm { code: String },
    Status,
}
#[derive(Subcommand)]
enum RecoveryCommand {
    /// Create (or replace) the recovery key and print it once.
    Create,
    Status,
    Remove,
}
#[derive(Subcommand)]
enum DevicesCommand {
    /// Sign out another device by its id (from `devices`).
    SignOut { id: String },
    /// Sign out every device except this one.
    SignOutOthers,
}
#[derive(clap::Args)]
struct ContactExportArgs {
    file: PathBuf,
    /// Calling code for national numbers. International numbers need a + or 00 prefix with this option.
    #[arg(long, value_parser = clap::value_parser!(u16).range(1..=999))]
    country_code: Option<u16>,
    /// Print the selected contact fields to stdout.
    #[arg(long, conflicts_with = "export")]
    show: bool,
    /// Write the selected fields as JSON to a new private local file.
    #[arg(long, value_name = "PATH")]
    export: Option<PathBuf>,
}

fn output_contact_export(
    args: &ContactExportArgs,
    result: impl FnOnce() -> Value,
    counts: Value,
) -> Result<()> {
    if args.show {
        return output(&result());
    }
    if let Some(destination) = &args.export {
        let data = serde_json::to_vec_pretty(&result())?;
        write_private(destination, &data).context("Could not write the contacts export")?;
    }
    output(&counts)
}

#[derive(Subcommand)]
enum Command {
    /// Inspect a Signal JSONL export entirely offline. Prints counts by default.
    ImportSignalExport(ContactExportArgs),
    /// Inspect Telegram Desktop's result.json entirely offline. Prints counts by default.
    ImportTelegramExport(ContactExportArgs),
    /// Send a signup verification code.
    EmailCode {
        email: String,
        #[arg(long, default_value_t = default_api())]
        api_url: String,
    },
    /// Create an account; password and code are prompted.
    Signup {
        email: String,
        username: String,
        verification_id: String,
        #[arg(long, default_value_t = default_api())]
        api_url: String,
    },
    /// Start with a device-local contact book and encrypted chat.
    StartAnonymous {
        #[arg(long, default_value_t = default_api())]
        api_url: String,
    },
    /// Upgrade this device to an account, using its existing journal password.
    UpgradeAccount {
        email: String,
        username: String,
        verification_id: String,
    },
    /// Authenticate a fresh device without replacing an existing journal. A code is emailed
    /// (or pass the `verification_id` from `email-code`); code and password are prompted.
    /// Alternatively approve the new device from a signed-in one (`pair`).
    Login {
        email: String,
        #[arg(long)]
        verification_id: Option<String>,
        #[arg(long, default_value_t = default_api())]
        api_url: String,
    },
    /// Approve a fresh CLI device through the web app.
    Pair {
        #[arg(long, default_value_t = default_api())]
        api_url: String,
    },
    /// Forgotten password on a fresh device: email code, then the recovery key, then a new
    /// password.
    Recover {
        email: String,
        #[arg(long)]
        verification_id: Option<String>,
        #[arg(long, default_value_t = default_api())]
        api_url: String,
    },
    /// Recent releases of this account's key material to new devices (and refused attempts).
    KeyReleases,
    Me,
    /// Sign out on this device: ends the session on the server (unless --local-only) and
    /// deletes this device's journal and media cache. Contacts and chats stay on your other
    /// devices; an anonymous device without a backup loses them.
    Logout {
        /// Only delete the local files; don't contact the server (no password needed).
        #[arg(long)]
        local_only: bool,
    },
    ChangePassword,
    /// Encrypted images and videos for chats and private posts.
    Media {
        #[command(subcommand)]
        action: MediaCommand,
    },
    /// Authenticator app (TOTP) for password login on new devices: `start` prints the setup key,
    /// `confirm CODE` enables it with a current code, `status` shows whether it is on.
    Authenticator {
        #[command(subcommand)]
        action: AuthenticatorCommand,
    },
    /// Recovery key (optional): create, status, remove.
    RecoveryKey {
        #[command(subcommand)]
        action: RecoveryCommand,
    },
    /// Devices signed in to this account; `sign-out ID` or `sign-out-others`.
    Devices {
        #[command(subcommand)]
        action: Option<DevicesCommand>,
    },
    /// Encrypted contact book: list, show, add, edit, delete, sync, photo, import.
    Contacts {
        #[command(subcommand)]
        action: Option<ContactsCommand>,
    },
    AddContact {
        name: String,
        #[arg(long)]
        signal: Option<String>,
        #[arg(long)]
        phone: Option<String>,
    },
    ImportContacts {
        path: PathBuf,
    },
    ImportSignal {
        link: String,
        name: String,
    },
    VerifyConnection {
        account_id: String,
    },
    /// Display a rotating in-person QR code and its copyable connection URL.
    ConnectionCode {
        /// Print one code and exit. Implied when output is redirected.
        #[arg(long)]
        once: bool,
    },
    /// Connect by pasting the URL from the other person's QR.
    ScanConnectionCode {
        token: String,
    },
    Connections,
    /// View an accepted peer's public profile card.
    PeerPublicCard {
        account_id: String,
    },
    People {
        #[arg(long, default_value = "")]
        query: String,
    },
    Connect {
        account_id: String,
        #[arg(long)]
        fingerprint: Option<String>,
    },
    Requests,
    /// Follow an account (see its public posts in the feed).
    Follow {
        account_id: String,
    },
    Accept {
        request_id: String,
    },
    ShareKeys,
    Post {
        text: String,
        #[arg(long, default_value = "public")]
        audience: String,
        #[arg(long)]
        parent: Option<String>,
    },
    Feed,
    Replies {
        post_id: String,
    },
    ChatCreate {
        #[arg(required = true)]
        members: Vec<String>,
    },
    Chats,
    ChatSend {
        chat_id: String,
        text: String,
    },
    ChatAdd {
        chat_id: String,
        account_id: String,
        #[arg(long)]
        device_id: Option<String>,
    },
    ChatRecover {
        chat_id: String,
    },
    ChatRemove {
        chat_id: String,
        account_id: String,
    },
    ChatHistory {
        chat_id: String,
    },
    HistoryExport {
        chat_id: String,
    },
    HistoryImport {
        path: PathBuf,
    },
    ChatSync {
        chat_id: String,
    },
    Retry,
    SendFile {
        chat_id: String,
        path: PathBuf,
    },
    DownloadFile {
        chat_id: String,
        message_id: String,
        destination: PathBuf,
    },
    /// Community spaces, optionally restricted to one city.
    Spaces {
        #[arg(long)]
        city: Option<String>,
    },
    /// Create a community (its identity and membership), optionally listed in a Space.
    CommunityCreate {
        title: String,
        #[arg(long)]
        space: Option<String>,
    },
    /// Create a private group channel for a community you own.
    CommunityChannelCreate {
        community: String,
        name: String,
        #[arg(long = "member")]
        members: Vec<String>,
    },
    /// Add a community space to the catalog.
    SpaceCreate {
        title: String,
        #[arg(long)]
        city: String,
        #[arg(long)]
        address: String,
        /// Decimal latitude and longitude, e.g. 52.52,13.405.
        #[arg(long)]
        coordinates: String,
        #[arg(long, default_value = "Makerspace")]
        category: String,
        #[arg(long, default_value = "")]
        description: String,
        #[arg(long)]
        hours: Option<String>,
        #[arg(long)]
        interest: Vec<String>,
    },
    /// Upcoming events you may see (public ones, and private ones of your audiences/invites).
    Events {
        /// Only public events with one of these curated interest ids (comma separated).
        #[arg(long)]
        interests: Option<String>,
    },
    /// Create an event. A physical address is required unless `--online-url` is given.
    EventCreate {
        title: String,
        /// RFC 3339 with offset, e.g. 2026-12-05T14:00:00+01:00.
        starts_at: String,
        ends_at: String,
        #[arg(long, default_value = "UTC")]
        timezone: String,
        #[arg(long)]
        address: Option<String>,
        /// Decimal latitude and longitude of a physical event.
        #[arg(long, requires = "address")]
        coordinates: Option<String>,
        #[arg(long, requires = "address")]
        venue: Option<String>,
        /// The id of the space the event happens at (required for a physical event).
        #[arg(long, requires = "address")]
        space: Option<String>,
        #[arg(long)]
        online_url: Option<String>,
        #[arg(long, default_value = "")]
        description: String,
        /// The event lives on another platform: its link (never fetched).
        #[arg(long)]
        external_url: Option<String>,
        /// public, met, close or invited.
        #[arg(long, default_value = "public")]
        audience: String,
        /// Connection ids to invite (audience invited).
        #[arg(long)]
        invite: Vec<String>,
        /// Who sees the address of a public event: everyone, or attendees (people who signed
        /// up; everyone else sees a randomly offset area circle).
        #[arg(long, default_value = "everyone")]
        address_for: String,
        /// Sign-ups need the host's approval.
        #[arg(long)]
        approval: bool,
        /// A required sign-up question (repeatable).
        #[arg(long)]
        question: Vec<String>,
        /// An optional sign-up question (repeatable).
        #[arg(long)]
        optional_question: Vec<String>,
    },
    EventShow {
        event_id: String,
    },
    /// Edit an event: only the given fields change.
    EventUpdate {
        event_id: String,
        #[arg(long)]
        title: Option<String>,
        #[arg(long)]
        description: Option<String>,
        #[arg(long)]
        starts_at: Option<String>,
        #[arg(long)]
        ends_at: Option<String>,
        #[arg(long)]
        address: Option<String>,
    },
    EventDelete {
        event_id: String,
    },
    /// going, interested or not_going.
    EventRsvp {
        event_id: String,
        status: String,
    },
    /// Sign up ("going"). `--answer q1=text` answers the sign-up form (sealed to the host).
    EventJoin {
        event_id: String,
        #[arg(long)]
        answer: Vec<String>,
    },
    /// The host accepts or declines a sign-up: accepted or declined.
    EventDecide {
        event_id: String,
        account_id: String,
        decision: String,
    },
    EventLeave {
        event_id: String,
    },
    /// The host's attendee list.
    EventAttendees {
        event_id: String,
    },
    /// Write the event's calendar file (.ics).
    EventIcs {
        event_id: String,
        destination: PathBuf,
    },
    /// Invited, changed and cancelled notices.
    ItemNotices,
    ProjectCreate {
        title: String,
        #[arg(long, default_value = "")]
        description: String,
        #[arg(long)]
        link: Vec<String>,
        /// public, met or close.
        #[arg(long, default_value = "public")]
        audience: String,
    },
    /// A person's projects (`me` for your own).
    Projects {
        account_id: String,
    },
    ProjectDelete {
        project_id: String,
    },
    DevelopmentEntitlement,
}
fn output(value: &Value) -> Result<()> {
    println!("{}", serde_json::to_string_pretty(value)?);
    Ok(())
}
/// Run a credential change; when the server asks to confirm it's you, email a code, ask for it
/// and try once more (docs/specs/account-security.md).
fn reauthenticated<R>(
    c: &mut Client<socialhub_client_core::native::NativeTransport>,
    mut change: impl FnMut(&mut Client<socialhub_client_core::native::NativeTransport>) -> Result<R>,
) -> Result<R> {
    match change(c) {
        Err(e) if e.to_string().contains("reauthentication_required") => {
            let sent = c.reauth_email_code()?;
            eprintln!("Confirm it's you: we emailed you a code.");
            let code = secret("Code from the email: ")?;
            c.reauthenticate(&json!({"method":"email","verification_id":sent["verification_id"],"code":code.trim()}))?;
            change(c)
        }
        result => result,
    }
}
fn secret(prompt: &str) -> Result<String> {
    if io::stdin().is_terminal() {
        return Ok(rpassword::prompt_password(prompt)?);
    }
    // Automated invocation may pipe secrets privately through stdin, never arguments or environment.
    eprint!("{prompt}");
    io::stderr().flush()?;
    let mut value = String::new();
    ensure!(
        io::stdin().read_line(&mut value)? > 0,
        "secret_input_required"
    );
    while value.ends_with(['\n', '\r']) {
        value.pop();
    }
    Ok(value)
}
fn password(confirm: bool) -> Result<String> {
    let value = secret("Password: ")?;
    if confirm {
        ensure!(value == secret("Confirm password: ")?, "Passwords differ");
    }
    Ok(value)
}
/// Email-code step of a new-device login: send a code (unless one was requested with
/// `email-code`), prompt for it and fetch the key material.
fn key_material(
    c: &mut Client<NativeTransport>,
    email: &str,
    verification_id: Option<String>,
) -> Result<Value> {
    let verification_id = match verification_id {
        Some(v) => v,
        None => {
            let sent = c.request_email_code(email)?;
            eprintln!("We sent a 6-digit code to {email}. It expires in 10 minutes.");
            sent["verification_id"]
                .as_str()
                .context("invalid_response")?
                .to_owned()
        }
    };
    let code = secret("Email code: ")?;
    c.fetch_key_material(email, &verification_id, code.trim())
}
fn store() -> SessionStore {
    SessionStore::new(
        std::env::var_os("SOCIALHUB_SESSION")
            .map(PathBuf::from)
            .unwrap_or_else(|| PathBuf::from(".local/client/default.json")),
    )
}
fn identity(client: &Client<NativeTransport>) -> Value {
    let mut account = client.account.clone();
    account["device_id"] = json!(client.device_id);
    account
}
fn qr(url: &str) -> Result<()> {
    let code = qrcode::QrCode::new(url.as_bytes())?;
    let width = code.width();
    let mut out = io::stdout().lock();
    // Two columns per module preserves square geometry in a terminal. Quiet zone is four modules.
    for y in 0..width + 8 {
        for x in 0..width + 8 {
            let dark = x >= 4
                && y >= 4
                && x < width + 4
                && y < width + 4
                && code[(x - 4, y - 4)] == qrcode::Color::Dark;
            write!(out, "{}", if dark { "  " } else { "██" })?;
        }
        writeln!(out)?;
    }
    Ok(())
}
fn fragment_url(api_url: &str, fields: &[(&str, String)]) -> String {
    let fragment = url::form_urlencoded::Serializer::new(String::new())
        .extend_pairs(fields.iter().map(|(k, v)| (*k, v.as_str())))
        .finish();
    format!("{}/#{}", api_url.trim_end_matches('/'), fragment)
}
fn pair(api_url: &str) -> Result<()> {
    let journal = store().locked()?;
    ensure!(!journal.exists(), "Choose a new SOCIALHUB_SESSION path");
    let mut c = Client::native(api_url)?;
    // X-Wing pairing key (docs/reports/post-quantum.md): the link carries its commitment.
    let keys = crypto(json!({"kem":"x-wing"}), "receiving_keypair")?;
    let pairing = c.post_json(
        "/pairing",
        json!({"receiving_public_key":keys["public_key"]}),
    )?;
    let fields = json!({"purpose":"device-pair","pair_id":pairing["id"],"receiving_public_key":keys["public_key"]});
    let web = web_url(&mut c, api_url);
    let url = fragment_url(
        &web,
        &[
            ("purpose", "device-pair".into()),
            ("pair_id", text(&pairing["id"])?.into()),
            (
                "receiving_public_key",
                socialhub_client_core::pairing::pair_key_commitment(&keys["public_key"])?,
            ),
        ],
    );
    println!("{url}");
    qr(&url)?;
    println!(
        "Match this code in the approving browser: {}",
        &digest(&fields)?[..12]
    );
    let deadline = Instant::now() + Duration::from_secs(300);
    let result = loop {
        if Instant::now() >= deadline {
            bail!("pairing_expired");
        }
        let response = c
            .request(Request {
                method: "GET".into(),
                path: format!("/pairing/{}", text(&pairing["id"])?),
                headers: BTreeMap::from([(
                    "X-Pair-Token".into(),
                    text(&pairing["poll_token"])?.into(),
                )]),
                ..Default::default()
            })?
            .json
            .context("invalid_pairing_response")?;
        if response["state"] == "approved" {
            break response;
        }
        std::thread::sleep(Duration::from_secs(2));
    };
    let local = password(true)?;
    recovery::check_password(&local)?;
    c.accept_pairing(text(&pairing["id"])?, &keys, &result, &local)?;
    journal.attach(&mut c);
    c.publish_device()?;
    journal.save(&c)?;
    c.request(Request {
        method: "POST".into(),
        path: format!("/pairing/{}/complete", text(&pairing["id"])?),
        headers: BTreeMap::from([("X-Pair-Token".into(), text(&pairing["poll_token"])?.into())]),
        ..Default::default()
    })?;
    c.sync_contacts()?;
    journal.save(&c)?;
    output(&identity(&c))
}
fn e6(view: &Value) -> Option<(i64, i64)> {
    Some((
        (view["latitude"].as_f64()? * 1e6).round() as i64,
        (view["longitude"].as_f64()? * 1e6).round() as i64,
    ))
}
/// A place from the display shape (decimal latitude/longitude) to the stored shape.
fn stored_place(view: &Value, keys: &[&str]) -> Result<Value> {
    let mut out = json!({});
    for k in keys {
        if let Some(v) = view.get(*k).filter(|v| !v.is_null()) {
            out[*k] = v.clone();
        }
    }
    if let Some((lat, lon)) = e6(view) {
        out["lat_e6"] = json!(lat);
        out["lon_e6"] = json!(lon);
    } else {
        ensure!(
            view.get("latitude").is_none_or(Value::is_null),
            "invalid_coordinates"
        );
    }
    Ok(out)
}
const ADDRESS_KEYS: [&str; 7] = [
    "label",
    "street",
    "housenumber",
    "postcode",
    "city",
    "country",
    "source",
];
const MET_KEYS: [&str; 6] = ["name", "address", "city", "country", "date", "source"];
fn account_from(text: &str) -> Result<Value> {
    let parsed = links::parse_contact_link(text).context("empty_account")?;
    let mut a = Value::Object(links::sanitize_account(&parsed).context("invalid_account")?);
    a["via"] = json!("paste");
    Ok(a)
}
fn typed_from(text: &str) -> Result<Value> {
    let (platform, value) = text
        .split_once(':')
        .context("use platform:value, e.g. signal:+49151…")?;
    let parsed =
        links::typed_account(&platform.to_lowercase(), value).map_err(anyhow::Error::msg)?;
    let mut a = Value::Object(links::sanitize_account(&parsed).context("invalid_account")?);
    a["via"] = json!("typed");
    Ok(a)
}
/// Build a contact edit from flags and/or a JSON file, on top of the current view.
fn contact_edit(f: &ContactFields, current: &Value) -> Result<(Edit, Option<Vec<u8>>)> {
    let mut e = Edit::default();
    let mut set = |k: &str, v: Value| {
        e.fields.insert(k.into(), v);
    };
    if let Some(path) = &f.json_file {
        let j: Value = serde_json::from_slice(&std::fs::read(path)?)?;
        let o = j.as_object().context("contact_json_object_required")?;
        for k in o.keys() {
            ensure!(
                [
                    "name",
                    "phone",
                    "email",
                    "notes",
                    "relationship",
                    "home_cities",
                    "home_address",
                    "met",
                    "accounts"
                ]
                .contains(&k.as_str()),
                "unknown_contact_field: {k}"
            );
        }
        for k in ["name", "phone", "email", "notes", "relationship"] {
            if let Some(v) = o.get(k) {
                set(k, v.clone());
            }
        }
        if let Some(c) = o.get("home_cities") {
            let mut list = vec![];
            for city in c.as_array().context("invalid_home_cities")? {
                list.push(if city.is_string() {
                    json!({"name":city})
                } else {
                    stored_place(city, &["name", "source"])?
                });
            }
            set("home_cities", json!(list));
        }
        if let Some(a) = o.get("home_address") {
            set(
                "home_address",
                if a.is_null() {
                    Value::Null
                } else {
                    stored_place(a, &ADDRESS_KEYS)?
                },
            );
        }
        if let Some(m) = o.get("met") {
            set(
                "met",
                if m.is_null() {
                    Value::Null
                } else {
                    stored_place(m, &MET_KEYS)?
                },
            );
        }
        for a in o
            .get("accounts")
            .and_then(Value::as_array)
            .into_iter()
            .flatten()
        {
            e.add_accounts.push(match a {
                Value::String(raw) => account_from(raw)?,
                _ => typed_from(&format!(
                    "{}:{}",
                    a["platform"].as_str().context("invalid_account")?,
                    a["value"].as_str().context("invalid_account")?
                ))?,
            });
        }
    }
    let mut set = |k: &str, v: Value| {
        e.fields.insert(k.into(), v);
    };
    if let Some(v) = &f.name {
        set("name", json!(v));
    }
    if let Some(v) = &f.phone {
        set("phone", json!(v));
    }
    if let Some(v) = &f.email {
        set("email", json!(v));
    }
    if let Some(v) = &f.notes {
        set("notes", json!(v));
    }
    if let Some(p) = &f.notes_file {
        set("notes", json!(std::fs::read_to_string(p)?));
    }
    if let Some(r) = &f.relationship {
        set(
            "relationship",
            json!(match r.as_str() {
                "met" => "met",
                "close-friend" | "close_friend" | "close" => "close_friend",
                _ => bail!("relationship must be met or close-friend"),
            }),
        );
    }
    if f.clear_home_cities {
        set("home_cities", json!([]));
    }
    if !f.home_cities.is_empty() {
        let mut list = vec![];
        for c in &f.home_cities {
            let (name, coords) = match c.rsplit_once('@') {
                Some((n, xy)) => (n, Some(contact_model::parse_coordinates(xy)?)),
                None => (c.as_str(), None),
            };
            let mut city = json!({"name":name.trim(),"source":"typed"});
            if let Some((lat, lon)) = coords {
                city["lat_e6"] = json!(lat);
                city["lon_e6"] = json!(lon);
            }
            list.push(city);
        }
        set("home_cities", json!(list));
    }
    if f.clear_home_address {
        set("home_address", Value::Null);
    } else if f.home_address.is_some() || f.home_address_coords.is_some() {
        let mut a =
            stored_place(&current["home_address"], &ADDRESS_KEYS).unwrap_or_else(|_| json!({}));
        if let Some(label) = &f.home_address {
            a = json!({"label":label,"source":"typed"});
        }
        ensure!(
            a.get("label").is_some(),
            "--home-address LABEL is required first"
        );
        if let Some(xy) = &f.home_address_coords {
            let (lat, lon) = contact_model::parse_coordinates(xy)?;
            a["lat_e6"] = json!(lat);
            a["lon_e6"] = json!(lon);
        }
        set("home_address", a);
    }
    if f.clear_met {
        set("met", Value::Null);
    } else if f.met_place.is_some() || f.met_coords.is_some() || f.met_date.is_some() {
        let mut m = if current["met"].is_object() {
            stored_place(&current["met"], &MET_KEYS)?
        } else {
            json!({})
        };
        if let Some(name) = &f.met_place {
            m["name"] = json!(name);
            m["source"] = json!("typed");
        }
        ensure!(
            m.get("name").is_some(),
            "--met-place NAME is required first"
        );
        if let Some(xy) = &f.met_coords {
            let (lat, lon) = contact_model::parse_coordinates(xy)?;
            m["lat_e6"] = json!(lat);
            m["lon_e6"] = json!(lon);
        }
        if let Some(d) = &f.met_date {
            ensure!(
                contact_model::valid_date(d),
                "--met-date must be YYYY-MM-DD"
            );
            m["date"] = json!(d);
        }
        set("met", m);
    }
    for a in &f.accounts {
        e.add_accounts.push(account_from(a)?);
    }
    for a in &f.typed_accounts {
        e.add_accounts.push(typed_from(a)?);
    }
    e.remove_accounts = f.remove_accounts.clone();
    let photo = match &f.photo {
        Some(p) => Some(std::fs::read(p)?),
        None => None,
    };
    Ok((e, photo))
}
/// Try to sync after a local change; offline or unreachable servers leave it queued.
fn sync_after(c: &mut Client<NativeTransport>, offline: bool) -> Result<Value> {
    if c.is_anonymous() {
        return c.sync_contacts();
    }
    if offline {
        return Ok(json!({"queued":c.contacts_pending()}));
    }
    match c.sync_contacts() {
        Ok(r) => Ok(r),
        Err(e) if matches!(e.to_string().as_str(), "transport_failed" | "offline") => {
            Ok(json!({"queued":c.contacts_pending(),"sync_error":e.to_string()}))
        }
        Err(e) => Err(e),
    }
}
fn contacts_command(
    c: &mut Client<NativeTransport>,
    action: ContactsCommand,
    offline: bool,
) -> Result<Value> {
    // Work on the latest copy: another device may have created or changed the contact.
    if matches!(
        action,
        ContactsCommand::Show { .. }
            | ContactsCommand::Edit { .. }
            | ContactsCommand::Delete { .. }
            | ContactsCommand::Photo { .. }
    ) {
        sync_after(c, offline)?;
    }
    Ok(match action {
        ContactsCommand::List => {
            if !offline {
                sync_after(c, offline)?;
            }
            c.contacts_list()?
        }
        ContactsCommand::Show { id } => c.contact_show(&id)?,
        ContactsCommand::Add { fields } => {
            let (edit, photo) = contact_edit(&fields, &Value::Null)?;
            let id = c.contact_edit(None, edit, photo.as_deref(), false)?;
            let sync = sync_after(c, offline)?;
            json!({"id":id,"contact":c.contact_show(&id)?,"sync":sync})
        }
        ContactsCommand::Edit { id, fields } => {
            let current = c.contact_show(&id)?;
            let (edit, photo) = contact_edit(&fields, &current)?;
            let id = c.contact_edit(Some(&id), edit, photo.as_deref(), fields.remove_photo)?;
            let sync = sync_after(c, offline)?;
            // A sync may have deleted it (edit of a contact deleted on another device).
            json!({"id":id,"contact":c.contact_show(&id).unwrap_or(Value::Null),"sync":sync})
        }
        ContactsCommand::Delete { id } => {
            let id = c.contact_delete(&id)?;
            json!({"deleted":id,"sync":sync_after(c, offline)?})
        }
        ContactsCommand::Sync => {
            ensure!(!offline, "offline");
            c.sync_contacts()?
        }
        ContactsCommand::Photo { id, destination } => {
            let data = c.contact_photo(&id)?;
            write_private(&destination, &data)?;
            json!({"saved":destination,"bytes":data.len()})
        }
        ContactsCommand::Import { path } => {
            let records = contacts::import_contacts(&path)?;
            let mut count = 0;
            for record in records.as_array().context("contact_list_required")? {
                import_one(c, record)?;
                count += 1;
            }
            json!({"imported":count,"sync":sync_after(c, offline)?})
        }
        ContactsCommand::ImportSignal { link, name } => {
            let record = contacts::signal_contact(&link, &name)?;
            let id = import_one(c, &record)?;
            json!({"id":id,"sync":sync_after(c, offline)?})
        }
    })
}
/// Imported (v1-shaped) records become v2 contacts on this device.
fn import_one(c: &mut Client<NativeTransport>, record: &Value) -> Result<String> {
    let legacy = contact_model::from_payload(record)?;
    let mut edit = Edit::default();
    for (k, r) in &legacy.fields {
        edit.fields.insert(k.clone(), r.value.clone());
    }
    edit.add_accounts = legacy
        .live_accounts()
        .into_iter()
        .map(|mut a| {
            if let Some(o) = a.as_object_mut() {
                o.remove("id");
                o.remove("added_at");
            }
            a
        })
        .collect();
    c.contact_edit(None, edit, None, false)
}
fn write_private(destination: &std::path::Path, data: &[u8]) -> Result<()> {
    let mut options = std::fs::OpenOptions::new();
    options.create_new(true).write(true);
    #[cfg(unix)]
    {
        use std::os::unix::fs::OpenOptionsExt;
        options.mode(0o600);
    }
    let mut file = options.open(destination)?;
    file.write_all(data)?;
    file.sync_all()?;
    Ok(())
}
/// The web app that approves pairing / opens connection links (`web_url` in /client-config).
fn web_url(c: &mut Client<NativeTransport>, api_url: &str) -> String {
    c.get("/client-config")
        .ok()
        .and_then(|v| v["web_url"].as_str().map(str::to_owned))
        .unwrap_or_else(|| api_url.to_owned())
}
fn finish_device(
    journal: &socialhub_client_core::native::SessionGuard,
    c: &mut Client<NativeTransport>,
) -> Result<()> {
    journal.attach(c);
    c.publish_device()?;
    journal.save(c)?;
    // A new device restores the whole contact book right away.
    c.sync_contacts()?;
    journal.save(c)
}
fn media_cache() -> Result<socialhub_client_core::native::DiskCache> {
    let journal = store().path;
    let mb: u64 = std::env::var("SOCIALHUB_MEDIA_CACHE_MB")
        .ok()
        .and_then(|v| v.parse().ok())
        .unwrap_or(512);
    socialhub_client_core::native::DiskCache::new(
        journal.with_extension("media-cache"),
        mb * 1024 * 1024,
    )
}
/// Prepare and queue one file (and its preview) in the journal; nothing is sent yet.
fn queue_media(
    c: &mut Client<NativeTransport>,
    path: &std::path::Path,
    preview: Option<&std::path::Path>,
    scope: &str,
    chat: Option<&str>,
) -> Result<Value> {
    let mut source = FileSource::open(path)?;
    let name = path.file_name().and_then(|n| n.to_str());
    let mut manifest = c.prepare_media(&mut source, scope, chat, name)?;
    if let Some(p) = preview {
        let mut ps = FileSource::open(p)?;
        let mut pm = c.prepare_media(&mut ps, scope, chat, None)?;
        pm["size"]
            .as_u64()
            .filter(|s| *s <= media::MAX_PREVIEW)
            .context("preview_too_large_max_1_mib")?;
        let pid = text(&pm["object_id"])?.to_owned();
        c.state["media_uploads"][&pid] = json!({"path":p,"manifest":pm});
        manifest["preview"] = pm.take();
    }
    let id = text(&manifest["object_id"])?.to_owned();
    c.state["media_uploads"][&id] = json!({"path":path,"manifest":manifest});
    Ok(manifest)
}
/// Upload every queued file, then deliver queued chat messages and posts whose media is ready.
fn resume_media(c: &mut Client<NativeTransport>) -> Result<Value> {
    let mut uploaded = 0;
    let pending: Vec<(String, Value)> = c.state["media_uploads"]
        .as_object()
        .map(|o| o.iter().map(|(k, v)| (k.clone(), v.clone())).collect())
        .unwrap_or_default();
    for (_, entry) in pending {
        let path = PathBuf::from(text(&entry["path"])?);
        let mut source = FileSource::open(&path).context("media_source_missing")?;
        uploaded += c.upload_media(&entry["manifest"], &mut source)?;
    }
    let outbox = c.state["media_outbox"]
        .as_array()
        .cloned()
        .unwrap_or_default();
    let mut delivered = vec![];
    for item in outbox {
        let result = if item["kind"] == "chat" {
            c.send_chat_media_file(text(&item["chat_id"])?, &item["media"][0])?
        } else {
            c.post_with_media(
                text(&item["text"])?,
                text(&item["audience"])?,
                None,
                item["media"].as_array().context("invalid_outbox")?,
            )?
        };
        if let Some(a) = c.state["media_outbox"].as_array_mut() {
            a.remove(0);
        }
        c.persist()?;
        delivered.push(result);
    }
    Ok(json!({"uploaded_chunks":uploaded,"delivered":delivered}))
}
fn media_command(
    c: &mut Client<NativeTransport>,
    action: MediaCommand,
    offline: bool,
) -> Result<Value> {
    let mut cache = media_cache()?;
    let queue = |c: &mut Client<NativeTransport>, item: Value| -> Result<Value> {
        if !c.state["media_outbox"].is_array() {
            c.state["media_outbox"] = json!([]);
        }
        c.state["media_outbox"].as_array_mut().unwrap().push(item);
        // Durable before any upload: an interrupted transfer resumes with `media resume`.
        c.persist()?;
        if offline {
            return Ok(json!({"queued":true}));
        }
        resume_media(c)
    };
    Ok(match action {
        MediaCommand::Send {
            chat_id,
            path,
            preview,
        } => {
            let manifest = queue_media(c, &path, preview.as_deref(), "chat", Some(&chat_id))?;
            let mut result = queue(
                c,
                json!({"kind":"chat","chat_id":chat_id,"media":[manifest]}),
            )?;
            result["object_id"] = manifest["object_id"].clone();
            result["size"] = manifest["size"].clone();
            result["mime"] = manifest["mime"].clone();
            result
        }
        MediaCommand::Post {
            text: body,
            audience,
            files,
            previews,
        } => {
            ensure!(audience != "public", "public_media_unsupported");
            let mut manifests = vec![];
            for (i, f) in files.iter().enumerate() {
                manifests.push(queue_media(
                    c,
                    f,
                    previews.get(i).map(PathBuf::as_path),
                    "post",
                    None,
                )?);
            }
            queue(
                c,
                json!({"kind":"post","text":body,"audience":audience,"media":manifests}),
            )?
        }
        MediaCommand::Download {
            chat_id,
            message_id,
            destination,
            range,
            preview,
        } => {
            let manifest = c.chat_media_manifest(&chat_id, &message_id)?;
            if preview {
                let data = c
                    .media_preview(&manifest, &mut cache)?
                    .context("no_preview")?;
                write_private(&destination, &data)?;
                return Ok(json!({"saved":destination,"bytes":data.len()}));
            }
            if let Some(r) = range {
                let (offset, len) = r.split_once(':').context("--range OFFSET:LEN")?;
                let data =
                    c.read_media_range(&manifest, offset.parse()?, len.parse()?, &mut cache)?;
                write_private(&destination, &data)?;
                return Ok(json!({"saved":destination,"bytes":data.len()}));
            }
            save_media(c, &manifest, &destination, &mut cache)?
        }
        MediaCommand::PostDownload {
            post_id,
            index,
            destination,
        } => {
            let record = c.get(&format!("/posts/{post_id}"))?;
            let post = c.read_post(&record)?;
            let manifest = post["body"]["media"]
                .get(index)
                .cloned()
                .context("media_not_found")?;
            save_media(c, &manifest, &destination, &mut cache)?
        }
        MediaCommand::Resume => resume_media(c)?,
    })
}
fn save_media(
    c: &mut Client<NativeTransport>,
    manifest: &Value,
    destination: &std::path::Path,
    cache: &mut socialhub_client_core::native::DiskCache,
) -> Result<Value> {
    let mut options = std::fs::OpenOptions::new();
    options.create_new(true).write(true);
    #[cfg(unix)]
    {
        use std::os::unix::fs::OpenOptionsExt;
        options.mode(0o600);
    }
    let mut file = options.open(destination)?;
    let result = c.download_media(manifest, &mut |b| Ok(file.write_all(b)?), cache);
    if let Err(e) = result {
        // Never leave a partially written or unverified file behind.
        drop(file);
        let _ = std::fs::remove_file(destination);
        return Err(e);
    }
    file.sync_all()?;
    Ok(
        json!({"saved":destination,"bytes":manifest["size"],"mime":manifest["mime"],"filename":manifest["filename"]}),
    )
}
fn local_contacts(
    c: &mut Client<NativeTransport>,
    command: Command,
    offline: bool,
) -> Result<Value> {
    let action = match command {
        Command::Contacts { action } => action.unwrap_or(ContactsCommand::List),
        Command::AddContact {
            name,
            signal,
            phone,
        } => {
            let fields = ContactFields {
                name: Some(name),
                phone,
                accounts: signal.into_iter().collect(),
                ..Default::default()
            };
            ContactsCommand::Add {
                fields: Box::new(fields),
            }
        }
        Command::ImportContacts { path } => ContactsCommand::Import { path },
        Command::ImportSignal { link, name } => ContactsCommand::ImportSignal { link, name },
        _ => unreachable!(),
    };
    contacts_command(c, action, offline)
}
fn show_connection_code(c: &mut Client<NativeTransport>, once: bool) -> Result<()> {
    let once = once || !io::stdout().is_terminal();
    let api_url = c.api_url.clone();
    let web = web_url(c, api_url.trim_end_matches("/api"));
    let mut first = true;
    loop {
        // The first code goes online (key registration, profile publish); every later one is
        // made locally, so the QR keeps rotating without the network (docs/specs/offline-qr.md).
        let local = c.qr_code_local(1);
        let code = match local {
            Ok(code) if !first && code["profile_key"].is_string() => code,
            local => match c.connection_code_with_profile() {
                Ok(code) => code,
                Err(error) => local.map_err(|_| error)?,
            },
        };
        first = false;
        let token = text(&code["token"])?;
        let link = match code["profile_key"].as_str() {
            Some(key) => format!("{}/connect#c={token}&k={key}", web.trim_end_matches('/')),
            None => format!("{}/connect#c={token}", web.trim_end_matches('/')),
        };
        if !once {
            print!("\x1b[2J\x1b[H");
            if c.is_anonymous() {
                println!("{NO_BACKUP}");
            }
        }
        qr(&link)?;
        println!("{link}");
        if once {
            return Ok(());
        }
        let refresh_ms = code["refresh_in_ms"]
            .as_u64()
            .context("invalid_connection_code")?;
        std::thread::sleep(Duration::from_millis(refresh_ms.clamp(50, 25_000)));
    }
}
fn run() -> Result<()> {
    let args = Args::parse();
    let offline = args.offline;
    let command = args.command;
    match command {
        Command::ImportSignalExport(ref args) => {
            let path = if args.file.is_dir() {
                args.file.join("main.jsonl")
            } else {
                args.file.clone()
            };
            let source = std::fs::File::open(path).context("Could not open the Signal export")?;
            let result = socialhub_client_core::import::signal::read_with_country_code(
                source,
                args.country_code.unwrap_or_default(),
                |_| {},
            )?;
            return output_contact_export(args, || json!(result), json!(result.counts));
        }
        Command::ImportTelegramExport(ref args) => {
            let source =
                std::fs::File::open(&args.file).context("Could not open the Telegram export")?;
            let result = socialhub_client_core::import::telegram::read_with_country_code(
                source,
                args.country_code.unwrap_or_default(),
                |_| {},
            )?;
            return output_contact_export(args, || json!(result), json!(result.counts));
        }
        Command::EmailCode { email, api_url } => {
            return output(
                &Client::native(&api_url)?
                    .post_json("/auth/email/request", json!({"email":email}))?,
            )
        }
        Command::StartAnonymous { api_url } => {
            ensure!(!offline, "offline");
            let journal = store().locked()?;
            eprintln!("{NO_BACKUP}");
            let mut c = if journal.exists() {
                let client = journal.load(&password(false)?)?;
                ensure!(
                    client.is_anonymous(),
                    "Choose an unused SOCIALHUB_SESSION path"
                );
                client
            } else {
                let mut client = Client::native(&api_url)?;
                journal.attach(&mut client);
                client.prepare_anonymous(&password(true)?)?;
                client
            };
            c.register_anonymous("cli")?;
            finish_device(&journal, &mut c)?;
            return output(&identity(&c));
        }
        Command::Signup {
            email,
            username,
            verification_id,
            api_url,
        } => {
            let journal = store().locked()?;
            ensure!(!journal.exists(), "Choose an unused SOCIALHUB_SESSION path");
            let mut c = Client::native(&api_url)?;
            let password = password(true)?;
            let code = secret("Email code: ")?;
            c.signup(&email, &username, &password, &verification_id, &code)?;
            finish_device(&journal, &mut c)?;
            return output(&identity(&c));
        }
        Command::Login {
            email,
            verification_id,
            api_url,
        } => {
            let journal = store().locked()?;
            ensure!(
                !journal.exists(),
                "Choose a new SOCIALHUB_SESSION path to preserve existing device state"
            );
            let mut c = Client::native(&api_url)?;
            let material = key_material(&mut c, &email, verification_id)?;
            // The material stays in memory: a mistyped password does not need a new code.
            for attempt in 1..=3 {
                match c.login_with_material(&email, &material, &password(false)?) {
                    Ok(_) => break,
                    Err(e) if e.to_string() == "wrong_password" && attempt < 3 => {
                        eprintln!("Wrong password, try again.")
                    }
                    Err(e) => return Err(e),
                }
            }
            finish_device(&journal, &mut c)?;
            return output(&identity(&c));
        }
        Command::Recover {
            email,
            verification_id,
            api_url,
        } => {
            let journal = store().locked()?;
            ensure!(
                !journal.exists(),
                "Choose a new SOCIALHUB_SESSION path to preserve existing device state"
            );
            let mut c = Client::native(&api_url)?;
            // Checked before a code is sent: a typo should not cost an email.
            let key = secret("Recovery key or backup code: ")?;
            let uses_backup = socialhub_client_core::recovery::is_backup_code(&key);
            if !uses_backup {
                socialhub_client_core::recovery::parse_key(&key)?;
            }
            eprintln!("Choose a new password.");
            let new_password = password(true)?;
            socialhub_client_core::recovery::check_password(&new_password)?;
            let verification_id = match verification_id {
                Some(id) => id,
                None => {
                    let result =
                        c.post_json("/auth/recovery/email-code", json!({"email":email}))?;
                    eprintln!("If an account exists, we sent a code that expires in 10 minutes.");
                    result["verification_id"]
                        .as_str()
                        .context("invalid_response")?
                        .to_owned()
                }
            };
            let code = secret("Email code: ")?;
            if uses_backup {
                c.recover_with_backup_code(
                    &email,
                    &verification_id,
                    code.trim(),
                    &key,
                    &new_password,
                )?;
                finish_device(&journal, &mut c)?;
                let mut result = identity(&c);
                result["recovered"] = json!(true);
                eprintln!("Your password was reset and this backup code has been used.");
                return output(&result);
            }
            let material = c.fetch_key_material(&email, &verification_id, code.trim())?;
            let recovered = c.recover_with_key(&email, &material, &key, &new_password)?;
            finish_device(&journal, &mut c)?;
            let mut result = identity(&c);
            result["recovered"] = json!(true);
            // The used key was replaced (docs/specs/account-security.md): show the new one once.
            result["recovery_key"] = recovered["recovery_key"].clone();
            eprintln!("Your old recovery key no longer works. Store this new recovery key offline; it is shown once.");
            result["next"] =
                json!("Your old recovery key no longer works. Keep the new one offline.");
            return output(&result);
        }
        Command::Pair { api_url } => return pair(&api_url),
        Command::Logout { local_only: true } => {
            let journal = store().locked()?;
            journal.wipe()?;
            return output(&json!({ "signed_out": "local" }));
        }
        _ => {}
    }
    let journal = store().locked()?;
    ensure!(
        journal.exists(),
        "Run start-anonymous, signup or login first"
    );
    let mut c = journal.load(&password(false)?)?;
    if c.is_anonymous() {
        eprintln!("{NO_BACKUP}");
        if matches!(
            command,
            Command::Contacts { .. }
                | Command::AddContact { .. }
                | Command::ImportContacts { .. }
                | Command::ImportSignal { .. }
        ) {
            let result = local_contacts(&mut c, command, false)?;
            journal.save(&c)?;
            return output(&result);
        }
    }
    if offline {
        c.transport.offline = true;
        let result = match command {
            Command::Contacts { action } => {
                contacts_command(&mut c, action.unwrap_or(ContactsCommand::List), true)?
            }
            Command::Media {
                action: action @ (MediaCommand::Send { .. } | MediaCommand::Post { .. }),
            } => media_command(&mut c, action, true)?,
            _ => bail!("--offline supports contacts commands and queuing media only"),
        };
        journal.save(&c)?;
        return output(&result);
    }
    let me = match c.get("/me") {
        Ok(me) => me,
        Err(e) if e.to_string() == "401: authentication_required" => {
            c.refresh_session()?;
            c.get("/me")?
        }
        Err(e) => return Err(e),
    };
    ensure!(
        me["revision"] == c.revision,
        "credential_revision_changed: login with current credentials"
    );
    if let Command::ConnectionCode { once } = command {
        journal.save(&c)?;
        // The display must leave the journal available to accept the request in another terminal.
        c.journal = None;
        drop(journal);
        return show_connection_code(&mut c, once);
    }
    if let Command::Logout { .. } = command {
        // Best effort: the local files go even when the server can't be reached.
        let server = c.post_json("/auth/logout", json!({})).is_ok();
        c.journal = None;
        journal.wipe()?;
        return output(&json!({ "signed_out": if server { "server_and_local" } else { "local" } }));
    }
    let result = match command {
        Command::Me => identity(&c),
        Command::KeyReleases => c.key_releases()?,
        Command::ChangePassword => {
            let new_password = password(true)?;
            reauthenticated(&mut c, |c| c.change_password(&new_password))?
        }
        Command::Devices { action } => match action {
            None => c.security_devices()?,
            Some(DevicesCommand::SignOut { id }) => c.sign_out_device(&id)?,
            Some(DevicesCommand::SignOutOthers) => c.sign_out_other_devices()?,
        },
        action @ (Command::Contacts { .. }
        | Command::AddContact { .. }
        | Command::ImportContacts { .. }
        | Command::ImportSignal { .. }) => local_contacts(&mut c, action, false)?,
        Command::Media { action } => media_command(&mut c, action, false)?,
        Command::Authenticator { action } => match action {
            AuthenticatorCommand::Start => c.authenticator_start()?,
            AuthenticatorCommand::Confirm { code } => c.authenticator_confirm(&code)?,
            AuthenticatorCommand::Status => c.authenticator_status()?,
        },
        Command::RecoveryKey { action } => match action {
            RecoveryCommand::Create => {
                let key = reauthenticated(&mut c, |c| c.create_recovery_key())?;
                eprintln!("Store this recovery key offline. It is shown once and unlocks your account if you forget your password. Anyone with it and your email address can unlock your data.");
                json!({"recovery_key":key})
            }
            RecoveryCommand::Status => c.recovery_status(),
            RecoveryCommand::Remove => {
                reauthenticated(&mut c, |c| c.remove_recovery_key())?;
                c.recovery_status()
            }
        },
        Command::VerifyConnection { account_id } => {
            let person = c.person(&account_id)?;
            json!({"account_id":account_id,"fingerprint":digest(&identity_fields(&person))?,"verification":"compare_with_the_other_person"})
        }
        Command::ScanConnectionCode { token } => {
            if let Some((_, fragment)) = token.trim().split_once("/connect#") {
                let fields: BTreeMap<_, _> = fragment
                    .split('&')
                    .filter_map(|field| field.split_once('='))
                    .collect();
                let token = fields.get("c").context("invalid_connection_code")?;
                let scan = c.preview_connection_code(token, fields.get("k").copied())?;
                c.redeem_connection_code(text(&scan["ticket"])?, token, &scan["peer"])?
            } else {
                c.scan_connection_code(token.trim())?
            }
        }
        Command::Connections => {
            let close = c.close_friends()?;
            let mut r = c.get("/connections")?;
            for row in r["connections"].as_array_mut().into_iter().flatten() {
                let id = row["peer"]["id"].as_str().unwrap_or("").to_owned();
                row["close"] = json!(close.contains(&id));
            }
            r
        }
        Command::PeerPublicCard { account_id } => c.peer_public_card(&account_id)?,
        Command::UpgradeAccount {
            email,
            username,
            verification_id,
        } => {
            if c.is_anonymous() {
                let code = secret("Email code: ")?;
                c.upgrade_anonymous(&email, &username, &verification_id, code.trim())?;
            } else {
                ensure!(
                    c.email == email.trim().to_lowercase() && c.account["username"] == username,
                    "This device already has an account"
                );
            }
            c.sync_contacts()?;
            identity(&c)
        }
        Command::People { query } => c.query("/people", "q", &query)?,
        Command::Connect {
            account_id,
            fingerprint,
        } => c.request_connection(&account_id, fingerprint.as_deref())?,
        Command::Requests => c.get("/connections/requests")?,
        Command::Follow { account_id } => c.follow(&account_id)?,
        Command::Accept { request_id } => c.accept_connection(&request_id)?,
        Command::ShareKeys => json!(c
            .share_audiences()?
            .as_array()
            .context("invalid_epochs")?
            .iter()
            .map(|e| json!({"id":e["id"],"kind":e["kind"],"version":e["version"]}))
            .collect::<Vec<_>>()),
        Command::Post {
            text,
            audience,
            parent,
        } => c.post(&text, &audience, parent.as_deref())?,
        Command::Feed => c.feed()?,
        Command::Replies { post_id } => {
            let response = c.get(&format!("/posts/{post_id}/replies"))?;
            let mut replies = vec![];
            for p in response["replies"].as_array().context("invalid_replies")? {
                replies.push(c.read_post(p)?);
            }
            json!(replies)
        }
        Command::ChatCreate { members } => json!({"id":c.create_chat(&members)?}),
        Command::Chats => c.get("/chats")?,
        Command::ChatSend { chat_id, text } => c.send_chat(&chat_id, &text)?,
        Command::ChatAdd {
            chat_id,
            account_id,
            device_id,
        } => c.change_chat_members(&chat_id, &account_id, false, device_id.as_deref())?,
        Command::ChatRecover { chat_id } => c.recover_chat(&chat_id)?,
        Command::ChatRemove {
            chat_id,
            account_id,
        } => c.change_chat_members(&chat_id, &account_id, true, None)?,
        Command::ChatHistory { chat_id } => c.history(&chat_id)?,
        Command::HistoryExport { chat_id } => c.export_history(&chat_id)?,
        Command::HistoryImport { path } => {
            c.import_history(&serde_json::from_slice(&std::fs::read(path)?)?)?
        }
        Command::ChatSync { chat_id } => {
            // The CLI journal is written synchronously inside `persist`, so the packets are
            // durable here and can be acknowledged (docs/specs/chat-history.md).
            let synced = c.sync_chat(&chat_id)?;
            let _ = c.flush_relay_acks();
            synced
        }
        Command::Retry => c.retry_outbox()?,
        Command::SendFile { chat_id, path } => {
            let data = std::fs::read(&path)?;
            let filename = path
                .file_name()
                .and_then(|p| p.to_str())
                .context("invalid_filename")?;
            let manifest = c.upload_file(&data, Some(&chat_id), "chat", filename)?;
            c.send_chat(
                &chat_id,
                &serde_json::to_string(&json!({"attachment":manifest}))?,
            )?
        }
        Command::DownloadFile {
            chat_id,
            message_id,
            destination,
        } => {
            let history = c.history(&chat_id)?;
            let message = history
                .as_array()
                .context("invalid_history")?
                .iter()
                .find(|m| m["id"] == message_id)
                .context("message_not_found")?;
            let payload: Value = serde_json::from_str(text(&message["body"]["text"])?)?;
            let data = c.download_file(&payload["attachment"])?;
            write_private(&destination, &data)?;
            json!({"saved":destination})
        }
        Command::Spaces { city } => c.spaces(city.as_deref())?,
        Command::CommunityCreate { title, space } => {
            let id = c.community_create(&title, space.as_deref())?;
            json!({"id": id, "title": title})
        }
        Command::CommunityChannelCreate {
            community,
            name,
            members,
        } => {
            let id = c.create_community_channel(&community, &name, &members)?;
            json!({"id": id, "community_id": community})
        }
        Command::SpaceCreate {
            title,
            city,
            address,
            coordinates,
            category,
            description,
            hours,
            interest,
        } => {
            let (lat, lon) = contact_model::parse_coordinates(&coordinates)?;
            let id = c.create_space(&title, json!({
                "city": city, "address": address, "category": category, "description": description,
                "lat_e6": lat, "lon_e6": lon, "hours": hours, "interests": interest,
            }))?;
            json!({"id": id, "title": title})
        }
        Command::Events { interests } => c.events_list(interests.as_deref())?,
        Command::EventCreate {
            title,
            starts_at,
            ends_at,
            timezone,
            address,
            coordinates,
            venue,
            space,
            online_url,
            description,
            external_url,
            audience,
            invite,
            address_for,
            approval,
            question,
            optional_question,
        } => {
            let mut e = json!({"title":title,"text":description,"starts_at":starts_at,"ends_at":ends_at,"timezone":timezone});
            let questions: Vec<Value> = question
                .iter()
                .map(|q| (q, true))
                .chain(optional_question.iter().map(|q| (q, false)))
                .enumerate()
                .map(|(i, (q, required))| json!({"id":format!("q{}", i + 1),"text":q,"required":required}))
                .collect();
            if approval || !questions.is_empty() {
                e["signup"] = json!({"approval":approval,"questions":questions});
            }
            match (address, online_url) {
                (Some(a), None) => {
                    let mut place = json!({"address": a});
                    if let Some(label) = venue {
                        place["label"] = json!(label);
                    }
                    if let Some(space) = space {
                        place["space_id"] = json!(space);
                    }
                    if let Some(coordinates) = coordinates {
                        let (lat, lon) = contact_model::parse_coordinates(&coordinates)?;
                        place["lat_e6"] = json!(lat);
                        place["lon_e6"] = json!(lon);
                    }
                    anyhow::ensure!(
                        ["everyone", "attendees"].contains(&address_for.as_str()),
                        "invalid_event_place"
                    );
                    place["visibility"] = json!(address_for);
                    e["place"] = place;
                }
                (None, Some(u)) => e["online"] = json!({"url":u}),
                (None, None) => anyhow::bail!("address_required"),
                _ => anyhow::bail!("invalid_event_place"),
            }
            if let Some(x) = external_url {
                e["external"] = json!({"url":x});
            }
            c.item_write("event", e, &audience, &invite, None)?
        }
        Command::EventShow { event_id } => c.event_get(&event_id)?,
        Command::EventUpdate {
            event_id,
            title,
            description,
            starts_at,
            ends_at,
            address,
        } => {
            let view = c.event_get(&event_id)?;
            let mut e = view["item"].clone();
            if let Some(v) = title {
                e["title"] = json!(v);
            }
            if let Some(v) = description {
                e["text"] = json!(v);
            }
            if let Some(v) = starts_at {
                e["starts_at"] = json!(v);
            }
            if let Some(v) = ends_at {
                e["ends_at"] = json!(v);
            }
            if let Some(v) = address {
                e.as_object_mut().context("invalid_item")?.remove("online");
                // The address choice stays.
                let visibility = e["place"]["visibility"].clone();
                e["place"] = json!({"address":v});
                if !visibility.is_null() {
                    e["place"]["visibility"] = visibility;
                }
            }
            let audience = match view["audience_kind"].as_str() {
                Some(a) => a.to_owned(),
                None => "public".into(),
            };
            c.item_write("event", e, &audience, &[], Some(&event_id))?
        }
        Command::EventDelete { event_id } => c.delete_post(&event_id)?,
        Command::EventRsvp { event_id, status } => c.rsvp(&event_id, &status)?,
        Command::EventJoin { event_id, answer } => {
            let mut answers = serde_json::Map::new();
            for a in answer {
                let (id, text) = a.split_once('=').context("invalid_answers")?;
                answers.insert(id.to_owned(), json!(text));
            }
            c.event_signup(&event_id, &Value::Object(answers))?
        }
        Command::EventDecide {
            event_id,
            account_id,
            decision,
        } => c.decide_signup(&event_id, &account_id, &decision)?,
        Command::EventLeave { event_id } => c.leave_event(&event_id)?,
        Command::EventAttendees { event_id } => c.attendees(&event_id)?,
        Command::EventIcs {
            event_id,
            destination,
        } => {
            let view = c.event_get(&event_id)?;
            write_private(
                &destination,
                socialhub_client_core::items::event_ics(&view)?.as_bytes(),
            )?;
            json!({"saved":destination})
        }
        Command::ItemNotices => c.item_notices()?,
        Command::ProjectCreate {
            title,
            description,
            link,
            audience,
        } => {
            let mut p = json!({"title":title,"text":description});
            if !link.is_empty() {
                p["links"] = json!(link.iter().map(|u| json!({"url":u})).collect::<Vec<_>>());
            }
            c.item_write("project", p, &audience, &[], None)?
        }
        Command::Projects { account_id } => {
            let id = if account_id == "me" {
                text(&c.account["id"])?.to_owned()
            } else {
                account_id
            };
            c.author_items(&id, "project")?
        }
        Command::ProjectDelete { project_id } => c.delete_post(&project_id)?,
        Command::DevelopmentEntitlement => c.post_json("/development/entitlement", json!({}))?,
        _ => unreachable!(),
    };
    journal.save(&c)?;
    output(&result)
}
fn main() {
    if let Err(error) = run() {
        eprintln!("{error}");
        std::process::exit(1);
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn command_contract_keeps_secrets_out_of_arguments() {
        assert!(Args::try_parse_from([
            "socialhub",
            "login",
            "alice@example.test",
            "--password",
            "secret"
        ])
        .is_err());
        assert!(Args::try_parse_from([
            "socialhub",
            "signup",
            "alice@example.test",
            "alice",
            "verification",
            "--code",
            "123456"
        ])
        .is_err());
        assert!(Args::try_parse_from(["socialhub", "people", "--query", "alice"]).is_ok());
        assert!(Args::try_parse_from([
            "socialhub",
            "chat-add",
            "chat",
            "account",
            "--device-id",
            "fresh-device"
        ])
        .is_ok());
        assert!(Args::try_parse_from([
            "socialhub",
            "post",
            "hello",
            "--audience",
            "met",
            "--parent",
            "parent-id"
        ])
        .is_ok());
    }
    #[test]
    fn connection_url_contains_only_public_verification_material() {
        let url = fragment_url(
            "http://localhost:8017",
            &[
                ("purpose", "met-request".into()),
                ("account_id", "account".into()),
                ("fingerprint", "fingerprint".into()),
            ],
        );
        assert_eq!(
            url,
            "http://localhost:8017/#purpose=met-request&account_id=account&fingerprint=fingerprint"
        );
        assert!(qrcode::QrCode::new(url.as_bytes()).is_ok());
    }
}
