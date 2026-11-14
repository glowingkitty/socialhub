//! Native encrypted SocialHub client. Passwords and verification codes are prompted privately.
use anyhow::{bail, ensure, Context, Result};
use clap::{Parser, Subcommand};
use serde_json::{json, Value};
use socialhub_client_core::{
    contacts, crypto, digest, identity_fields,
    native::{NativeTransport, SessionStore},
    text, uid, Client, Request,
};
use std::{
    collections::BTreeMap,
    io::{self, IsTerminal, Write},
    path::PathBuf,
    time::{Duration, Instant},
};

const LOCAL_API: &str = "http://localhost:8017";
#[derive(Parser)]
#[command(name = "socialhub", about = "SocialHub encrypted client", version)]
struct Args {
    #[command(subcommand)]
    command: Command,
}
#[derive(Subcommand)]
enum Command {
    /// Send a signup verification code.
    EmailCode {
        email: String,
        #[arg(long,default_value=LOCAL_API)]
        api_url: String,
    },
    /// Create an account; password and code are prompted.
    Signup {
        email: String,
        username: String,
        verification_id: String,
        #[arg(long,default_value=LOCAL_API)]
        api_url: String,
    },
    /// Authenticate a fresh device without replacing an existing journal.
    Login {
        email: String,
        #[arg(long,default_value=LOCAL_API)]
        api_url: String,
    },
    /// Approve a fresh CLI device through the web app.
    Pair {
        #[arg(long,default_value=LOCAL_API)]
        api_url: String,
    },
    Me,
    ChangePassword,
    Contacts,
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
    ConnectionCode {
        #[arg(long,default_value=LOCAL_API)]
        api_url: String,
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
    Events,
    EventCreate {
        title: String,
        starts_at: String,
        ends_at: String,
        #[arg(long, default_value = "")]
        description: String,
        #[arg(long)]
        external_url: Option<String>,
    },
    EventJoin {
        event_id: String,
    },
    DevelopmentEntitlement,
}
fn output(value: &Value) -> Result<()> {
    println!("{}", serde_json::to_string_pretty(value)?);
    Ok(())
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
    let keys = crypto(json!({}), "receiving_keypair")?;
    let pairing = c.post_json(
        "/pairing",
        json!({"receiving_public_key":keys["public_key"]}),
    )?;
    let fields = json!({"purpose":"device-pair","pair_id":pairing["id"],"receiving_public_key":keys["public_key"]});
    let url = fragment_url(
        api_url,
        &[
            ("purpose", "device-pair".into()),
            ("pair_id", text(&pairing["id"])?.into()),
            ("receiving_public_key", text(&keys["public_key"])?.into()),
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
    c.accept_pairing(text(&pairing["id"])?, &keys, &result, &password(true)?)?;
    journal.attach(&mut c);
    c.publish_device()?;
    journal.save(&c)?;
    c.request(Request {
        method: "POST".into(),
        path: format!("/pairing/{}/complete", text(&pairing["id"])?),
        headers: BTreeMap::from([("X-Pair-Token".into(), text(&pairing["poll_token"])?.into())]),
        ..Default::default()
    })?;
    output(&identity(&c))
}
fn run() -> Result<()> {
    let command = Args::parse().command;
    match command {
        Command::EmailCode { email, api_url } => {
            return output(
                &Client::native(&api_url)?
                    .post_json("/auth/email/request", json!({"email":email}))?,
            )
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
            journal.attach(&mut c);
            c.publish_device()?;
            journal.save(&c)?;
            return output(&identity(&c));
        }
        Command::Login { email, api_url } => {
            let journal = store().locked()?;
            ensure!(
                !journal.exists(),
                "Choose a new SOCIALHUB_SESSION path to preserve existing device state"
            );
            let mut c = Client::native(&api_url)?;
            c.login(&email, &password(false)?)?;
            journal.attach(&mut c);
            c.publish_device()?;
            journal.save(&c)?;
            return output(&identity(&c));
        }
        Command::Pair { api_url } => return pair(&api_url),
        _ => {}
    }
    let journal = store().locked()?;
    ensure!(journal.exists(), "Run signup or login first");
    let mut c = journal.load(&password(false)?)?;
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
    let result=match command {
        Command::Me=>identity(&c),Command::ChangePassword=>c.change_password(&password(true)?)?,Command::Contacts=>c.records("contact")?,
        Command::AddContact {name,signal,phone}=>json!({"id":c.save_record(&json!({"name":name,"signal":signal,"phone":phone}),"contact",None,0)?}),
        Command::ImportContacts {path}=>{let records=contacts::import_contacts(&path)?;let mut count=0;for record in records.as_array().context("contact_list_required")? {c.save_record(record,"contact",None,0)?;count+=1;}json!({"imported":count})},
        Command::ImportSignal {link,name}=>json!({"id":c.save_record(&contacts::signal_contact(&link,&name)?,"contact",None,0)?}),
        Command::VerifyConnection {account_id}=>{let person=c.person(&account_id)?;json!({"account_id":account_id,"fingerprint":digest(&identity_fields(&person))?,"verification":"compare_with_the_other_person"})},
        Command::ConnectionCode {api_url}=>{let url=fragment_url(&api_url,&[("purpose","met-request".into()),("account_id",text(&c.account["id"])?.into()),("fingerprint",digest(&identity_fields(&c.account))?)]);qr(&url)?;println!("{url}");journal.save(&c)?;return Ok(());},
        Command::People {query}=>c.query("/people","q",&query)?,Command::Connect {account_id,fingerprint}=>c.request_connection(&account_id,fingerprint.as_deref())?,Command::Requests=>c.get("/connections/requests")?,Command::Accept {request_id}=>c.accept_connection(&request_id)?,
        Command::ShareKeys=>json!(c.share_audiences()?.as_array().context("invalid_epochs")?.iter().map(|e|json!({"id":e["id"],"kind":e["kind"],"version":e["version"]})).collect::<Vec<_>>()),
        Command::Post {text,audience,parent}=>c.post(&text,&audience,parent.as_deref())?,Command::Feed=>c.feed()?,
        Command::Replies {post_id}=>{let response=c.get(&format!("/posts/{post_id}/replies"))?;let mut replies=vec![];for p in response["replies"].as_array().context("invalid_replies")? {replies.push(c.read_post(p)?);}json!(replies)},
        Command::ChatCreate {members}=>json!({"id":c.create_chat(&members)?}),Command::Chats=>c.get("/chats")?,Command::ChatSend {chat_id,text}=>c.send_chat(&chat_id,&text)?,
        Command::ChatAdd {chat_id,account_id,device_id}=>c.change_chat_members(&chat_id,&account_id,false,device_id.as_deref())?,Command::ChatRecover {chat_id}=>c.recover_chat(&chat_id)?,Command::ChatRemove {chat_id,account_id}=>c.change_chat_members(&chat_id,&account_id,true,None)?,
        Command::ChatHistory {chat_id}=>c.history(&chat_id)?,Command::HistoryExport {chat_id}=>c.export_history(&chat_id)?,Command::HistoryImport {path}=>c.import_history(&serde_json::from_slice(&std::fs::read(path)?)?)?,Command::ChatSync {chat_id}=>c.sync_chat(&chat_id)?,Command::Retry=>c.retry_outbox()?,
        Command::SendFile {chat_id,path}=>{let data=std::fs::read(&path)?;let filename=path.file_name().and_then(|p|p.to_str()).context("invalid_filename")?;let manifest=c.upload_file(&data,Some(&chat_id),"chat",filename)?;c.send_chat(&chat_id,&serde_json::to_string(&json!({"attachment":manifest}))?)?},
        Command::DownloadFile {chat_id,message_id,destination}=>{
            let history=c.history(&chat_id)?;let message=history.as_array().context("invalid_history")?.iter().find(|m|m["id"]==message_id).context("message_not_found")?;
            let payload:Value=serde_json::from_str(text(&message["body"]["text"])?)?;let data=c.download_file(&payload["attachment"])?;
            let mut options=std::fs::OpenOptions::new();options.create_new(true).write(true);
            #[cfg(unix)] {use std::os::unix::fs::OpenOptionsExt;options.mode(0o600);}
            let mut file=options.open(&destination)?;file.write_all(&data)?;file.sync_all()?;json!({"saved":destination})
        },
        Command::Events=>c.get("/events")?,Command::EventCreate {title,starts_at,ends_at,description,external_url}=>c.post_json("/events",json!({"id":uid(),"title":title,"description":description,"starts_at":starts_at,"ends_at":ends_at,"external_url":external_url}))?,Command::EventJoin {event_id}=>c.post_json(&format!("/events/{event_id}/join"),json!({}))?,Command::DevelopmentEntitlement=>c.post_json("/development/entitlement",json!({}))?,
        _=>unreachable!(),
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
