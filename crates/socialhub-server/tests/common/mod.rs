#![allow(dead_code)]
pub mod cli;
use anyhow::Result;
use serde_json::{json, Value};
use socialhub_client_core::{Client, Request, Response, Transport};
use socialhub_server::{AppState, Settings};
use sqlx::{postgres::PgPoolOptions, Row};
use std::{collections::BTreeMap, path::PathBuf};
use tokio::runtime::Runtime;

pub const PASSWORD: &str = "correct horse battery staple 2026";
pub type Sdk = Client<Http>;
type Hook = Box<dyn FnMut(&Request) -> Result<()>>;
pub struct Http {
    pub base: String,
    inner: reqwest::blocking::Client,
    pub before: Option<Hook>,
    pub after: Option<Hook>,
    pub seen: Vec<String>,
    /// Everything each request sent (path, query, headers, JSON and body bytes as text), for
    /// tests that prove a secret never reaches the server.
    pub sent: Vec<String>,
    /// Send the next matching (method, path prefix) request, then lose its response once.
    pub lose_response: Option<(String, String)>,
    /// Request and byte counters for benchmarks.
    pub requests: u64,
    pub bytes_up: u64,
    pub bytes_down: u64,
    /// Wall time inside completed HTTP requests, counting a parallel batch once.
    pub http_time: std::time::Duration,
    /// Headers added to every request (e.g. `X-Forwarded-For`).
    pub headers: BTreeMap<String, String>,
    /// Simulated network round trip added to every request (benchmarks; zero by default).
    pub latency: std::time::Duration,
}
impl Http {
    pub fn new(base: &str) -> Self {
        Self {
            base: base.into(),
            inner: reqwest::blocking::Client::builder()
                .timeout(std::time::Duration::from_secs(30))
                .build()
                .unwrap(),
            before: None,
            after: None,
            seen: vec![],
            sent: vec![],
            lose_response: None,
            requests: 0,
            bytes_up: 0,
            bytes_down: 0,
            http_time: std::time::Duration::ZERO,
            headers: BTreeMap::new(),
            latency: std::time::Duration::ZERO,
        }
    }
}
impl Transport for Http {
    fn request(&mut self, request: Request) -> Result<Response> {
        if let Some(mut hook) = self.before.take() {
            hook(&request)?;
        }
        self.seen.push(request.path.clone());
        self.sent.push(format!(
            "{} {:?} {:?} {} {}",
            request.path,
            request.query,
            request.headers,
            request
                .json
                .as_ref()
                .map(|j| j.to_string())
                .unwrap_or_default(),
            request
                .body
                .as_deref()
                .map(String::from_utf8_lossy)
                .unwrap_or_default()
        ));
        let method = reqwest::Method::from_bytes(request.method.as_bytes())?;
        let mut builder = self
            .inner
            .request(method, format!("{}{}", self.base, request.path))
            .query(&request.query);
        for (key, value) in self.headers.iter().chain(&request.headers) {
            builder = builder.header(key, value);
        }
        self.requests += 1;
        if !self.latency.is_zero() {
            std::thread::sleep(self.latency);
        }
        if let Some(value) = &request.json {
            self.bytes_up += serde_json::to_vec(value)
                .map(|v| v.len() as u64)
                .unwrap_or(0);
            builder = builder.json(value);
        }
        if let Some(value) = &request.body {
            self.bytes_up += value.len() as u64;
            builder = builder.body(value.clone());
        }
        let started = std::time::Instant::now();
        let result = builder.send()?;
        let status = result.status().as_u16();
        let body = result.bytes()?.to_vec();
        self.http_time += started.elapsed();
        self.bytes_down += body.len() as u64;
        if let Some(mut hook) = self.after.take() {
            hook(&request)?;
        }
        if self
            .lose_response
            .as_ref()
            .is_some_and(|(m, p)| *m == request.method && request.path.starts_with(p.as_str()))
        {
            self.lose_response = None;
            anyhow::bail!("connection_lost_after_commit");
        }
        Ok(Response {
            status,
            json: serde_json::from_slice(&body).ok(),
            body,
        })
    }
    fn request_many(&mut self, requests: Vec<Request>, parallel: usize) -> Vec<Result<Response>> {
        // Fault-injection hooks run one request at a time, and like a dropped connection
        // nothing after the first failure is sent.
        if self.before.is_some() || self.after.is_some() || self.lose_response.is_some() {
            let mut out = Vec::with_capacity(requests.len());
            let mut failed = false;
            for r in requests {
                if failed {
                    out.push(Err(anyhow::anyhow!("not_sent_after_failure")));
                    continue;
                }
                let result = self.request(r);
                failed = result.is_err();
                out.push(result);
            }
            return out;
        }
        for r in &requests {
            self.seen.push(r.path.clone());
            self.sent.push(format!(
                "{} {:?} {:?} {}",
                r.path,
                r.query,
                r.headers,
                r.json.as_ref().map(|j| j.to_string()).unwrap_or_default()
            ));
            self.requests += 1;
            self.bytes_up += r.body.as_ref().map(Vec::len).unwrap_or(0) as u64
                + r.json
                    .as_ref()
                    .and_then(|v| serde_json::to_vec(v).ok())
                    .map(|v| v.len() as u64)
                    .unwrap_or(0);
        }
        // Parallel requests share one round trip.
        if !self.latency.is_zero() && !requests.is_empty() {
            std::thread::sleep(self.latency);
        }
        let (inner, base, extra) = (&self.inner, &self.base, &self.headers);
        let started = std::time::Instant::now();
        let out = socialhub_client_core::native::parallel_requests(requests, parallel, |request| {
            let method = reqwest::Method::from_bytes(request.method.as_bytes())?;
            let mut builder = inner
                .request(method, format!("{base}{}", request.path))
                .query(&request.query);
            for (key, value) in extra.iter().chain(&request.headers) {
                builder = builder.header(key, value);
            }
            if let Some(value) = &request.json {
                builder = builder.json(value);
            }
            if let Some(value) = request.body {
                builder = builder.body(value);
            }
            let result = builder.send()?;
            let status = result.status().as_u16();
            let body = result.bytes()?.to_vec();
            Ok(Response {
                status,
                json: serde_json::from_slice(&body).ok(),
                body,
            })
        });
        self.http_time += started.elapsed();
        for r in out.iter().flatten() {
            self.bytes_down += r.body.len() as u64;
        }
        out
    }
}

/// The space of `System::seed_space`.
pub const SPACE: &str = "7d1c2b3a-4e5f-4a6b-8c7d-9e0f1a2b3c4d";

pub struct System {
    pub runtime: Runtime,
    pub state: AppState,
    pub base: String,
    pub schema: String,
    pub scratch: tempfile::TempDir,
    admin: sqlx::PgPool,
    stop: Option<tokio::sync::oneshot::Sender<()>>,
    server: Option<tokio::task::JoinHandle<()>>,
}
impl System {
    pub fn new() -> Self {
        Self::configured(|_| {})
    }
    pub fn configured(configure: impl FnOnce(&mut Settings)) -> Self {
        let runtime = Runtime::new().unwrap();
        let schema = format!("rust_test_{}", uuid::Uuid::new_v4().simple());
        let scratch = tempfile::tempdir().unwrap();
        let (state, admin, base, stop, server) = runtime.block_on(async {
            let mut settings = Settings {
                development: true,
                allow_development_fixtures: true,
                ..Settings::default()
            };
            // Bulk tests post far faster than people; tests of the post limit set their own.
            settings.limits.account.posts = socialhub_server::limits::Window::default();
            // The same for the monthly and daily plan quotas; quota tests turn them back on.
            settings.limits.quotas.enabled = false;
            settings.limits.account.events = socialhub_server::limits::Window::default();
            settings.limits.account.projects = socialhub_server::limits::Window::default();
            settings.limits.account.item_edits = socialhub_server::limits::Window::default();
            // Every test signs up from 127.0.0.1, and some register many guests or open many
            // codes: the per-address signup limit, the proof-of-work spike and the lookup
            // limits are off unless a test turns them on (tests/throwaway_accounts.rs,
            // tests/link_limits.rs).
            settings.limits.signups_per_ip = socialhub_server::limits::Window::default();
            settings.limits.guest_pow.per_minute = u32::MAX;
            settings.limits.lookups = socialhub_server::limits::LookupLimits {
                code_inspects: Default::default(),
                contact_invite_inspects: Default::default(),
                pairing_creates: Default::default(),
                pairing_lookups: Default::default(),
            };
            // An empty CSAM provider list means "unavailable" (public pictures wait): tests get
            // the mock, which matches only a generated pattern (tests/fail_loudly.rs empties it).
            settings.csam.hash_providers = vec!["mock".into()];
            let admin = PgPoolOptions::new()
                .max_connections(2)
                .connect(&settings.database_url)
                .await
                .expect("Start local services with docker compose up -d");
            sqlx::query(&format!("CREATE SCHEMA {schema}"))
                .execute(&admin)
                .await
                .unwrap();
            settings.database_url =
                format!("{}?options=-csearch_path%3D{schema}", settings.database_url);
            settings.s3_bucket = format!("socialhub-{}", schema.replace('_', "-"));
            let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
            let base = format!("http://localhost:{}", listener.local_addr().unwrap().port());
            settings.origin = base.clone();
            // Rate-limit counters live in the shared Dragonfly: keep each test server apart.
            settings.limits.namespace = schema.clone();
            configure(&mut settings);
            let state = AppState::connect(settings).await.unwrap();
            state.migrate().await.unwrap();
            state.objects.initialize().await.unwrap();
            let (stop, shutdown) = tokio::sync::oneshot::channel();
            let app = socialhub_server::app(state.clone())
                .into_make_service_with_connect_info::<std::net::SocketAddr>();
            let server = tokio::spawn(async move {
                axum::serve(listener, app)
                    .with_graceful_shutdown(async {
                        let _ = shutdown.await;
                    })
                    .await
                    .unwrap();
            });
            (state, admin, base, stop, server)
        });
        Self {
            runtime,
            state,
            base,
            schema,
            scratch,
            admin,
            stop: Some(stop),
            server: Some(server),
        }
    }
    /// Restarts the server on the same address and data with changed settings, as a release that
    /// flips a switch does.
    pub fn restart(&mut self, change: impl FnOnce(&mut Settings)) {
        let _ = self.stop.take().unwrap().send(());
        let old = self.server.take().unwrap();
        let mut settings = self.state.settings.clone();
        change(&mut settings);
        let address = self.base.replace("http://localhost", "127.0.0.1");
        let (state, stop, server) = self.runtime.block_on(async {
            // Waits until every open connection is closed, so no request reaches the old one.
            old.await.unwrap();
            let state = AppState::connect(settings).await.unwrap();
            state.migrate().await.unwrap();
            let listener = tokio::net::TcpListener::bind(&address).await.unwrap();
            let (stop, shutdown) = tokio::sync::oneshot::channel();
            let app = socialhub_server::app(state.clone())
                .into_make_service_with_connect_info::<std::net::SocketAddr>();
            let server = tokio::spawn(async move {
                axum::serve(listener, app)
                    .with_graceful_shutdown(async {
                        let _ = shutdown.await;
                    })
                    .await
                    .unwrap();
            });
            (state, stop, server)
        });
        self.state = state;
        self.stop = Some(stop);
        self.server = Some(server);
    }
    pub fn client(&self) -> Sdk {
        Client::new(&self.base, Http::new(&self.base)).unwrap()
    }
    pub fn user(&self, name: &str, paid: bool) -> Sdk {
        self.user_adapter(name, paid, "openmls")
    }
    pub fn user_adapter(&self, name: &str, paid: bool, adapter: &str) -> Sdk {
        let mut client = self.client();
        client.adapter = adapter.into();
        let email = format!("{name}-{}@example.test", self.schema);
        let verification = client
            .post_json("/auth/email/request", json!({"email":email}))
            .unwrap();
        let id = verification["verification_id"].as_str().unwrap();
        let code = mailbox_code(id);
        client.signup(&email, name, PASSWORD, id, &code).unwrap();
        if paid {
            client
                .post_json("/development/entitlement", json!({}))
                .unwrap();
        }
        client
    }
    /// A visible space for events to happen at (every in-person event names one).
    pub fn seed_space(&self) -> &'static str {
        self.sql(&format!("INSERT INTO spaces(id,title,category,description,address,city,lat_e6,lon_e6,source_name,source_url,source_licence,sources)
            VALUES('{SPACE}','Test Hall','Hall','A hall for tests.','Tempelhofer Feld, Berlin','Berlin',52473000,13401000,'Test','https://example.org/','operator-published facts','[]') ON CONFLICT DO NOTHING"));
        SPACE
    }
    pub fn sql(&self, sql: &str) {
        self.runtime
            .block_on(sqlx::raw_sql(sql).execute(&self.state.pool))
            .unwrap();
    }
    pub fn count(&self, sql: &str) -> i64 {
        self.runtime
            .block_on(sqlx::query_scalar(sql).fetch_one(&self.state.pool))
            .unwrap()
    }
    pub fn json(&self, sql: &str) -> Value {
        self.runtime
            .block_on(sqlx::query_scalar(sql).fetch_one(&self.state.pool))
            .unwrap()
    }
    /// Work off one queued public audio clip (audio_moderation.rs); false when none was queued.
    pub fn audio_moderation_step(&self) -> bool {
        self.runtime
            .block_on(socialhub_server::audio_moderation::step(&self.state))
            .unwrap()
    }
    pub fn maintain(&self) -> Value {
        self.runtime
            .block_on(socialhub_server::worker::maintain(&self.state))
            .unwrap()
    }
    pub fn object(&self, id: &str) -> Vec<u8> {
        self.runtime.block_on(self.state.objects.get(id)).unwrap()
    }
    pub fn request(
        &self,
        method: &str,
        path: &str,
        token: Option<&str>,
        body: Value,
    ) -> reqwest::blocking::Response {
        let mut r = reqwest::blocking::Client::new()
            .request(
                reqwest::Method::from_bytes(method.as_bytes()).unwrap(),
                format!("{}{path}", self.base),
            )
            .json(&body);
        if let Some(token) = token {
            r = r.bearer_auth(token);
        }
        r.send().unwrap()
    }
    pub fn local_path(&self, name: &str) -> PathBuf {
        self.scratch.path().join(name)
    }
}
impl Drop for System {
    fn drop(&mut self) {
        if let Some(stop) = self.stop.take() {
            let _ = stop.send(());
        }
        self.runtime.block_on(async {
            if let Some(server) = self.server.take() {
                let _ = server.await;
            }
            if let Ok(rows) = sqlx::query("SELECT id FROM attachments")
                .fetch_all(&self.state.pool)
                .await
            {
                for row in rows {
                    let id: String = row.get("id");
                    let _ = self.state.objects.delete(&id).await;
                }
            }
            let _ = self.state.objects.delete_bucket().await;
            self.state.pool.close().await;
            let _ = sqlx::query(&format!("DROP SCHEMA {} CASCADE", self.schema))
                .execute(&self.admin)
                .await;
            self.admin.close().await;
        });
    }
}
/// The code the development server wrote for `verification_id` (the file is removed).
pub fn mailbox_code(verification_id: &str) -> String {
    let mailbox = [
        PathBuf::from("../../.local/development-mailbox"),
        PathBuf::from(".local/development-mailbox"),
    ]
    .into_iter()
    .map(|p| p.join(verification_id))
    .find(|p| p.is_file())
    .expect("development mailbox entry");
    let mail: Value = serde_json::from_slice(&std::fs::read(&mailbox).unwrap()).unwrap();
    std::fs::remove_file(mailbox).unwrap();
    mail["code"].as_str().unwrap().to_owned()
}
/// Request an email code and read it from the development mailbox: (verification id, code).
pub fn email_code(client: &mut Sdk, address: &str) -> (String, String) {
    let sent = client.request_email_code(address).unwrap();
    let id = sent["verification_id"].as_str().unwrap().to_owned();
    let code = mailbox_code(&id);
    (id, code)
}
/// Password login on a new device, with the emailed code the server requires first.
pub fn sign_in(client: &mut Sdk, address: &str, password: &str) -> Result<Value> {
    let (id, code) = email_code(client, address);
    client.login(address, password, &id, &code)
}
pub fn email(system: &System, name: &str) -> String {
    format!("{name}-{}@example.test", system.schema)
}
pub fn id(value: &Value) -> String {
    value["id"].as_str().unwrap().into()
}
pub fn field(value: &Value, name: &str) -> String {
    value[name].as_str().unwrap().into()
}
pub fn connect(a: &mut Sdk, b: &mut Sdk) {
    let code = b.connection_code().unwrap();
    let r = a
        .scan_connection_code(code["token"].as_str().unwrap())
        .unwrap();
    b.accept_connection(&id(&r)).unwrap();
    a.share_audiences().unwrap();
}
pub fn put(client: &mut Sdk, path: &str, body: Value) -> Result<Value> {
    client.call("PUT", path, Some(body), BTreeMap::new())
}
pub fn delete(client: &mut Sdk, path: &str) -> Result<Value> {
    client.call("DELETE", path, None, BTreeMap::new())
}
pub fn fail<T>(result: Result<T>, message: &str) {
    match result {
        Ok(_) => panic!("expected rejection: {message}"),
        Err(error) => assert!(
            format!("{error:#}").contains(message),
            "expected {message}, got {error:#}"
        ),
    }
}
pub fn post_body(client: &mut Sdk, post: &str) -> Value {
    let record = client.get(&format!("/posts/{post}")).unwrap();
    client.read_post(&record).unwrap()["body"].clone()
}
pub fn messages(client: &mut Sdk, chat: &str) -> Vec<String> {
    client
        .history(chat)
        .unwrap()
        .as_array()
        .unwrap()
        .iter()
        .map(|m| field(&m["body"], "text"))
        .collect()
}
pub fn read_json(path: impl AsRef<std::path::Path>) -> Value {
    serde_json::from_slice(&std::fs::read(path).unwrap()).unwrap()
}
