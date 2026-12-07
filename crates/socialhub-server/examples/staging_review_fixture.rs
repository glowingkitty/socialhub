//! Operator-only seed and MLS device maintenance for TestFlight Beta App Review.
use anyhow::{ensure, Context, Result};
use image::{codecs::jpeg::JpegEncoder, Rgb, RgbImage};
use rand::Rng;
use serde_json::{json, Value};
use socialhub_client_core::{
    media::MemorySource,
    native::{NativeTransport, SessionStore},
    recovery, text, Client,
};
use socialhub_server::{
    authenticator::{REVIEW_EMAIL, REVIEW_ORIGIN},
    security::{hash, random_token, uid},
    AppState, Settings,
};
use std::{
    env, fs,
    io::Read,
    path::Path,
    thread,
    time::{Duration, Instant},
};

const API: &str = "https://socialhub-api.glowingkitty.com/api";
const CONTACT: &str = "appreview-contact@socialhub.glowingkitty.com";
const STATE_DIR: &str = "/var/lib/socialhub-review/state";
const CHATS: &str = "/var/lib/socialhub-review/state/chats.json";
type Device = Client<NativeTransport>;

fn main() -> Result<()> {
    let settings = Settings::from_env()?;
    ensure!(
        settings.origin.trim_end_matches('/') == REVIEW_ORIGIN && !settings.development,
        "review fixtures are restricted to SocialHub staging"
    );
    let password =
        env::var("SOCIALHUB_APP_REVIEW_PASSWORD").context("review password is missing")?;
    recovery::check_password(&password)?;
    let store = SessionStore::new(Path::new(STATE_DIR).join("reviewer.json"));
    match env::args().nth(1).as_deref() {
        Some("seed" | "reset") => {
            let store = store.locked()?;
            let contact_password = random_token();
            let reset = env::args().nth(1).as_deref() == Some("reset");
            let rt = tokio::runtime::Runtime::new()?;
            let state = rt.block_on(AppState::connect(settings))?;
            rt.block_on(prepare(&state, reset))?;
            if Path::new(CHATS).exists() {
                fs::remove_file(CHATS)?;
            }
            let mut reviewer = provision(&rt, &state, REVIEW_EMAIL, "appreview", &password)?;
            store.attach(&mut reviewer);
            reviewer.persist()?;
            let mut contact = provision(&rt, &state, CONTACT, "review_contact", &contact_password)?;
            let chats = seed(&mut reviewer, &mut contact)?;
            fs::write(CHATS, serde_json::to_vec(&chats)?)?;
            println!("Review profiles, posts and chats are ready");
        }
        Some("maintain") => {
            let chats: Vec<String> = serde_json::from_slice(&fs::read(CHATS)?)?;
            let mut reviewer = store.locked()?.load(&password)?;
            reviewer.refresh_session()?;
            let mut last_refresh = Instant::now();
            loop {
                if last_refresh.elapsed() >= Duration::from_secs(3600) {
                    reviewer.refresh_session()?;
                    last_refresh = Instant::now();
                }
                for chat in &chats {
                    if let Err(error) = reviewer.maintain_group(chat) {
                        eprintln!("Review device could not maintain a seeded chat: {error}");
                    }
                }
                thread::sleep(Duration::from_secs(8));
            }
        }
        Some("verify") => verify(&password)?,
        _ => anyhow::bail!("usage: staging_review_fixture seed|reset|maintain|verify"),
    }
    Ok(())
}

async fn prepare(s: &AppState, reset: bool) -> Result<()> {
    let accounts: Vec<(String, bool)> =
        sqlx::query_as("SELECT id, synthetic FROM accounts WHERE email IN ($1, $2)")
            .bind(REVIEW_EMAIL)
            .bind(CONTACT)
            .fetch_all(&s.pool)
            .await?;
    ensure!(
        accounts.is_empty() || reset && accounts.iter().all(|(_, synthetic)| *synthetic),
        "review addresses already exist; reset only accepts the dedicated fixture accounts"
    );
    for (id, _) in accounts {
        socialhub_server::privacy::erase(s, &id)
            .await
            .map_err(|e| anyhow::anyhow!(e.detail))?;
    }
    Ok(())
}

fn provision(
    rt: &tokio::runtime::Runtime,
    s: &AppState,
    email: &str,
    name: &str,
    password: &str,
) -> Result<Device> {
    let id = uid();
    let code = format!("{:06}", rand::thread_rng().gen_range(0..1_000_000));
    let verifier = hash(format!("{id}{code}").as_bytes());
    rt.block_on(async {
        if s.settings.signup_email_allowlist {
            socialhub_server::signup_access::allow(s, email).await?;
        }
        sqlx::query(
            "INSERT INTO email_verifications (id,email,verifier,expires_at,attempts,used)
             VALUES ($1,$2,$3,now()+interval '10 minutes',0,false)",
        )
        .bind(&id)
        .bind(email)
        .bind(&verifier)
        .execute(&s.pool)
        .await?;
        Ok::<(), anyhow::Error>(())
    })?;
    let mut client = Device::native(API)?;
    client.signup(email, name, password, &id, &code)?;
    let updated = rt.block_on(
        sqlx::query(
            "UPDATE accounts SET plan='plus', profile_status='validated',
                             discovery_listed=false, message_requests_open=false
          WHERE id=$1 AND email=$2 AND synthetic",
        )
        .bind(text(&client.account["id"])?)
        .bind(email)
        .execute(&s.pool),
    )?;
    ensure!(
        updated.rows_affected() == 1,
        "review account was not flagged as a fixture"
    );
    client.publish_device()?;
    Ok(client)
}

fn seed(reviewer: &mut Device, contact: &mut Device) -> Result<[String; 2]> {
    reviewer.set_private_name("App Reviewer")?;
    contact.set_private_name("Jamie Demo")?;
    contact.set_public_profile(json!({"name":"Jamie Demo","city":"Berlin"}))?;
    let qr = contact.connection_code()?;
    let request = reviewer.scan_connection_code(text(&qr["token"])?)?;
    contact.accept_connection(text(&request["id"])?)?;
    reviewer.share_audiences()?;
    contact.share_audiences()?;

    let public = contact.post(
        "A Sunday walk by the canal, followed by coffee.",
        "public",
        None,
    )?;
    ensure!(
        public["status"] == "published",
        "the public fixture post is awaiting moderation"
    );
    contact.post(
        "Thanks for meeting up. See you at the next walk!",
        "met",
        None,
    )?;
    let jpeg = landscape()?;
    let mut source = MemorySource(&jpeg);
    let image = contact.prepare_media(&mut source, "post", None, Some("canal-dusk.jpg"))?;
    contact.upload_media(&image, &mut source)?;
    contact.post_with_media(
        "A little illustration of the canal at dusk.",
        "met",
        None,
        &[image],
    )?;

    let peer = [text(&contact.account["id"])?.to_owned()];
    let direct = reviewer.create_chat(&peer)?;
    contact.sync_chat(&direct)?;
    contact.send_chat(&direct, "Hi! It was great meeting you on the canal walk.")?;
    reviewer.send_chat(&direct, "Likewise. Shall we do it again next Sunday?")?;
    contact.send_chat(&direct, "Sounds good. Let's meet at the footbridge.")?;
    let group = reviewer.create_group("Sunday Walk", &peer, None)?;
    contact.sync_chat(&group)?;
    contact.send_chat(
        &group,
        "Sunday Walk starts at the footbridge. Bring a warm layer!",
    )?;
    Ok([direct, group])
}

fn verify(password: &str) -> Result<()> {
    let mut code = String::new();
    std::io::stdin().take(7).read_to_string(&mut code)?;
    ensure!(
        code.len() == 6 && code.bytes().all(|b| b.is_ascii_digit()),
        "expected six digits on stdin"
    );
    let mut client = Device::native(API)?;
    let material = client.fetch_authenticator_material(REVIEW_EMAIL, &code)?;
    client.login_with_material(REVIEW_EMAIL, &material, password)?;
    client.publish_device()?;
    ensure!(
        !client.connections_synced()?.is_empty(),
        "the reviewer has no seeded contact"
    );
    ensure!(
        client
            .feed()?
            .as_array()
            .is_some_and(|posts| posts.len() >= 3),
        "the reviewer cannot read the seeded posts"
    );
    ensure!(
        !client.get("/public/events")?["community_events"]
            .as_array()
            .is_none_or(Vec::is_empty),
        "no events to browse"
    );
    ensure!(
        !client.get("/public/spaces")?["spaces"]
            .as_array()
            .is_none_or(Vec::is_empty),
        "no spaces to browse"
    );

    let chats: Vec<String> = serde_json::from_slice(&fs::read(CHATS)?)?;
    let deadline = Instant::now() + Duration::from_secs(90);
    loop {
        if client.enrol_pending(&chats)?["pending"]
            .as_array()
            .is_some_and(Vec::is_empty)
        {
            break;
        }
        ensure!(
            Instant::now() < deadline,
            "review device enrolment did not finish"
        );
        thread::sleep(Duration::from_secs(3));
    }
    for chat in &chats {
        ensure!(
            !client.history(chat)?.as_array().is_none_or(Vec::is_empty),
            "seeded chat history is empty"
        );
        client.send_chat(chat, "The review account is ready to send messages.")?;
    }
    let post = client.post("Review account setup check.", "met", None)?;
    client.delete_post(text(&post["id"])?)?;
    let jpeg = landscape()?;
    let mut source = MemorySource(&jpeg);
    let image = client.prepare_media(&mut source, "post", None, Some("canal-dusk.jpg"))?;
    client.upload_media(&image, &mut source)?;
    let post =
        client.post_with_media("Review account photo setup check.", "met", None, &[image])?;
    client.delete_post(text(&post["id"])?)?;
    println!(
        "Verified reviewer login, contact, posts, photo upload, both chats, events and spaces"
    );
    Ok(())
}

// An original fixture illustration. All pixels are generated by this project.
fn landscape() -> Result<Vec<u8>> {
    let image = RgbImage::from_fn(480, 320, |x, y| {
        let bank = 200 + x.abs_diff(240) / 9;
        let sun = x.abs_diff(352).pow(2) + y.abs_diff(103).pow(2) < 38 * 38;
        Rgb(if sun {
            [252, 206, 126]
        } else if y < 200 {
            [175 + (y / 5) as u8, 118 + (y / 4) as u8, 154]
        } else if y < bank {
            [61, 93, 88]
        } else {
            [73, 110 + ((y - 200) / 4) as u8, 144]
        })
    });
    let mut jpeg = Vec::new();
    JpegEncoder::new_with_quality(&mut jpeg, 88).encode_image(&image)?;
    Ok(jpeg)
}
