//! The background actor that owns the core client (like the OpenMates TUI's network actor).
//! The UI sends `Job`s and receives `Reply`s over channels, stamped with an epoch so stale
//! replies can be dropped. Every job reports its timing for the debug panel.
//!
//! All domain work (crypto, sync, grants, pagination) is a `socialhub-client-core` call; this
//! module only sequences calls, measures them and converts results into display models.
use crate::model::{self, Chat, Event, Person, Post, Space};
use anyhow::{Context, Result};
use serde_json::{json, Value};
use socialhub_client_core::{
    contact_model::Edit,
    instrument::Counting,
    native::{NativeTransport, SessionGuard, SessionStore},
    pairing::Pairing,
    Client,
};
use std::{
    collections::{BTreeMap, HashMap},
    path::PathBuf,
    sync::mpsc::{self, Receiver, Sender},
    thread,
    time::Instant,
};

/// Network counters, shared between the counting transport and the worker.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct NetStats {
    pub requests: u64,
    pub bytes: u64,
    pub errors: u64,
    pub net_ms: f64,
    /// Route (ids collapsed) → (requests, milliseconds).
    pub routes: BTreeMap<String, (u64, f64)>,
}
impl NetStats {
    pub fn since(&self, earlier: &NetStats) -> NetStats {
        NetStats {
            requests: self.requests.saturating_sub(earlier.requests),
            bytes: self.bytes.saturating_sub(earlier.bytes),
            errors: self.errors.saturating_sub(earlier.errors),
            net_ms: (self.net_ms - earlier.net_ms).max(0.0),
            routes: self
                .routes
                .iter()
                .filter_map(|(k, (n, ms))| {
                    let (n0, ms0) = earlier.routes.get(k).copied().unwrap_or_default();
                    (n > &n0).then(|| (k.clone(), (n - n0, ms - ms0)))
                })
                .collect(),
        }
    }
}

/// The core's counting transport around the native one (`instrument::Counting`).
pub type Tx = Counting<NativeTransport>;

pub fn counting(api_url: &str) -> Result<Tx> {
    Ok(Counting::new(NativeTransport::new(api_url)?))
}

/// Current counters of a client's counting transport.
pub fn stats_of(c: &Client<Tx>) -> NetStats {
    let t = &c.transport;
    NetStats {
        requests: t.total.requests,
        bytes: t.total.bytes_down + t.total.bytes_up,
        errors: 0,
        net_ms: t.total.micros as f64 / 1000.0,
        routes: t
            .by_path
            .iter()
            .map(|(k, v)| (k.clone(), (v.requests, v.micros as f64 / 1000.0)))
            .collect(),
    }
}

/// One measured job for the debug panel.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Timing {
    pub label: String,
    pub total_ms: f64,
    pub net: NetStats,
    /// Local crypto/verify time where the job measures it (feed/replies/history opening).
    pub decrypt_ms: Option<f64>,
    pub items: usize,
    pub unreadable: usize,
}
impl Timing {
    /// Time spent outside the network (crypto, parsing, journal writes).
    pub fn local_ms(&self) -> f64 {
        (self.total_ms - self.net.net_ms).max(0.0)
    }
}

#[derive(Clone, Debug, PartialEq)]
pub enum Auth {
    /// A saved device journal exists; it needs the local password.
    Locked { path: String },
    /// No journal yet: log in, sign up or pair.
    SignedOut,
}

/// Fields of the add-contact form, already validated by the core where it can.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct NewContact {
    pub name: String,
    /// Sanitized accounts from `links::parse_contact_link` / `typed_account`.
    pub accounts: Vec<Value>,
    pub met: Option<String>,
    pub home_cities: Vec<String>,
    pub phone: Option<String>,
    pub close: bool,
}

/// Work for the core actor. `Debug` prints only the job name: jobs carry passwords and codes.
#[derive(Clone, PartialEq)]
pub enum Job {
    Init,
    Unlock {
        password: String,
    },
    Login {
        api_url: String,
        email: String,
        password: String,
        verification_id: String,
        code: String,
    },
    EmailCode {
        api_url: String,
        email: String,
    },
    Signup {
        api_url: String,
        email: String,
        username: String,
        password: String,
        verification_id: String,
        code: String,
    },
    PairStart {
        api_url: String,
    },
    PairPoll,
    PairFinish {
        password: String,
    },
    People {
        sync: bool,
    },
    Feed {
        reset: bool,
    },
    Comments {
        post_id: String,
    },
    Publish {
        text: String,
        audience: String,
        parent: Option<String>,
        location: Option<Value>,
    },
    Like {
        post_id: String,
        like: bool,
    },
    Follow {
        account_id: String,
    },
    Meet {
        account_id: String,
    },
    SetRelation {
        person: Box<Person>,
        close: bool,
    },
    SaveContact(NewContact),
    Events,
    JoinEvent {
        event_id: String,
    },
    Spaces,
    SaveSpace {
        space_id: String,
        save: bool,
    },
    Chats,
    OpenChat {
        chat_id: String,
    },
    SendChat {
        chat_id: String,
        text: String,
    },
    NewChat {
        account_ids: Vec<String>,
    },
    Logout,
}

#[derive(Clone, Debug, PartialEq)]
pub enum Reply {
    Auth(Auth),
    SignedIn {
        username: String,
        account_id: String,
    },
    CodeSent {
        verification_id: String,
        delivery: String,
    },
    Pairing {
        url: String,
        code: String,
    },
    PairApproved,
    People(Vec<Person>),
    Feed {
        posts: Vec<Post>,
        append: bool,
        more: bool,
    },
    Comments {
        post_id: String,
        comments: Vec<model::Comment>,
    },
    Events(Vec<Event>),
    Spaces(Vec<Space>),
    Chats(Vec<Chat>),
    Chat(Chat),
    /// The server does not offer this feature (404/405): show it as unavailable, not broken.
    Unavailable {
        feature: String,
    },
    Status(String),
    Error {
        job: String,
        message: String,
    },
    Timing(Timing),
}

pub struct Config {
    pub api_url: String,
    pub session: PathBuf,
    pub page_size: u32,
}

pub struct Handle {
    tx: Sender<(u64, Job)>,
    pub rx: Receiver<(u64, Reply)>,
}
impl Handle {
    pub fn send(&self, epoch: u64, job: Job) {
        let _ = self.tx.send((epoch, job));
    }
}

pub fn spawn(config: Config) -> Handle {
    let (tx, jobs) = mpsc::channel::<(u64, Job)>();
    let (out, rx) = mpsc::channel();
    thread::Builder::new()
        .name("socialhub-core".into())
        .spawn(move || {
            let mut w = Worker::new(config);
            while let Ok((epoch, job)) = jobs.recv() {
                let label = job_label(&job);
                let before = w.net();
                let start = Instant::now();
                let mut replies = vec![];
                let result = w.run(job, &mut |r| replies.push(r));
                for r in replies {
                    let _ = out.send((epoch, r));
                }
                let net = w.net().since(&before);
                let mut timing = std::mem::take(&mut w.last);
                timing.label = label.clone();
                timing.total_ms = start.elapsed().as_secs_f64() * 1000.0;
                timing.net = net;
                if let Err(e) = result {
                    let message = friendly(&e);
                    let feature_missing = message.starts_with("404") || message.starts_with("405");
                    let _ = out.send((
                        epoch,
                        if feature_missing {
                            Reply::Unavailable { feature: label }
                        } else {
                            Reply::Error {
                                job: label,
                                message,
                            }
                        },
                    ));
                }
                let _ = out.send((epoch, Reply::Timing(timing)));
            }
        })
        .expect("spawn core worker");
    Handle { tx, rx }
}

fn job_label(job: &Job) -> String {
    job.name().to_string()
}

impl Job {
    pub fn name(&self) -> &'static str {
        match self {
            Job::Init => "Init",
            Job::Unlock { .. } => "Unlock",
            Job::Login { .. } => "Login",
            Job::EmailCode { .. } => "EmailCode",
            Job::Signup { .. } => "Signup",
            Job::PairStart { .. } => "PairStart",
            Job::PairPoll => "PairPoll",
            Job::PairFinish { .. } => "PairFinish",
            Job::People { .. } => "People",
            Job::Feed { .. } => "Feed",
            Job::Comments { .. } => "Comments",
            Job::Publish { .. } => "Publish",
            Job::Like { .. } => "Like",
            Job::Follow { .. } => "Follow",
            Job::Meet { .. } => "Meet",
            Job::SetRelation { .. } => "SetRelation",
            Job::SaveContact(_) => "SaveContact",
            Job::Events => "Events",
            Job::JoinEvent { .. } => "JoinEvent",
            Job::Spaces => "Spaces",
            Job::SaveSpace { .. } => "SaveSpace",
            Job::Chats => "Chats",
            Job::OpenChat { .. } => "OpenChat",
            Job::SendChat { .. } => "SendChat",
            Job::NewChat { .. } => "NewChat",
            Job::Logout => "Logout",
        }
    }
}
impl std::fmt::Debug for Job {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str(self.name())
    }
}

fn friendly(e: &anyhow::Error) -> String {
    let text = format!("{e:#}");
    match text.as_str() {
        t if t.contains("transport_failed") => {
            "Can't reach the SocialHub server. Is the local stack running?".into()
        }
        t if t.contains("password_unwrap") || t.contains("decrypt") => {
            "Wrong password, or this journal belongs to another account.".into()
        }
        _ => text,
    }
}

struct Worker {
    config: Config,
    client: Option<Client<Tx>>,
    guard: Option<SessionGuard>,
    pairing: Option<(Client<Tx>, Pairing, Value)>,
    cursor: Option<i64>,
    feed_done: bool,
    audiences: BTreeMap<String, String>,
    close_ids: HashMap<String, bool>,
    last: Timing,
}

impl Worker {
    fn new(config: Config) -> Self {
        Self {
            config,
            client: None,
            guard: None,
            pairing: None,
            cursor: None,
            feed_done: false,
            audiences: BTreeMap::new(),
            close_ids: HashMap::new(),
            last: Timing::default(),
        }
    }
    fn store(&self) -> SessionStore {
        SessionStore::new(self.config.session.clone())
    }
    fn fresh(&self, api_url: &str) -> Result<Client<Tx>> {
        Client::new(api_url, counting(api_url)?)
    }
    /// Counters of the live clients (signed-in and pairing).
    fn net(&self) -> NetStats {
        let mut n = self.client.as_ref().map(stats_of).unwrap_or_default();
        if let Some((c, ..)) = &self.pairing {
            let p = stats_of(c);
            n.requests += p.requests;
            n.bytes += p.bytes;
            n.net_ms += p.net_ms;
            for (k, v) in p.routes {
                let e = n.routes.entry(k).or_default();
                e.0 += v.0;
                e.1 += v.1;
            }
        }
        n
    }
    fn c(&mut self) -> Result<&mut Client<Tx>> {
        self.client.as_mut().context("Not signed in")
    }
    fn me(&self) -> String {
        self.client
            .as_ref()
            .and_then(|c| c.account["username"].as_str())
            .unwrap_or_default()
            .to_string()
    }
    /// Lock and claim a new journal path for a fresh device.
    fn claim_journal(&mut self) -> Result<SessionGuard> {
        let guard = self.store().locked()?;
        anyhow::ensure!(
            !guard.exists(),
            "A device journal already exists at {}; unlock it, or start with --session <new path>",
            guard.path().display()
        );
        Ok(guard)
    }
    fn finish_device(
        &mut self,
        mut c: Client<Tx>,
        guard: SessionGuard,
        emit: &mut dyn FnMut(Reply),
    ) -> Result<()> {
        guard.attach(&mut c);
        c.publish_device()?;
        guard.save(&c)?;
        c.sync_contacts()?;
        guard.save(&c)?;
        self.signed_in(c, guard, emit);
        Ok(())
    }
    fn signed_in(&mut self, c: Client<Tx>, guard: SessionGuard, emit: &mut dyn FnMut(Reply)) {
        emit(Reply::SignedIn {
            username: c.account["username"].as_str().unwrap_or("").into(),
            account_id: c.account["id"].as_str().unwrap_or("").into(),
        });
        self.client = Some(c);
        self.guard = Some(guard);
    }

    fn run(&mut self, job: Job, emit: &mut dyn FnMut(Reply)) -> Result<()> {
        match job {
            Job::Init => {
                let store = self.store();
                emit(Reply::Auth(if store.exists() {
                    Auth::Locked {
                        path: store.path.display().to_string(),
                    }
                } else {
                    Auth::SignedOut
                }));
            }
            Job::Unlock { password } => {
                let guard = self.store().locked()?;
                let record: Value = serde_json::from_slice(&std::fs::read(guard.path())?)?;
                let url = record["api_url"]
                    .as_str()
                    .context("invalid_journal")?
                    .to_owned();
                let mut c = Client::from_record(&record, &password, counting(&url)?)?;
                guard.attach(&mut c);
                self.signed_in(c, guard, emit);
            }
            Job::Login {
                api_url,
                email,
                password,
                verification_id,
                code,
            } => {
                let guard = self.claim_journal()?;
                let mut c = self.fresh(&api_url)?;
                c.login(&email, &password, &verification_id, &code)?;
                self.finish_device(c, guard, emit)?;
            }
            Job::EmailCode { api_url, email } => {
                let mut c = self.fresh(&api_url)?;
                let r = c.post_json("/auth/email/request", json!({"email":email}))?;
                emit(Reply::CodeSent {
                    verification_id: r["verification_id"].as_str().unwrap_or("").into(),
                    delivery: r["delivery"].as_str().unwrap_or("email").into(),
                });
            }
            Job::Signup {
                api_url,
                email,
                username,
                password,
                verification_id,
                code,
            } => {
                let guard = self.claim_journal()?;
                let mut c = self.fresh(&api_url)?;
                c.signup(&email, &username, &password, &verification_id, &code)?;
                self.finish_device(c, guard, emit)?;
            }
            Job::PairStart { api_url } => {
                let mut c = self.fresh(&api_url)?;
                let p = c.start_pairing()?;
                emit(Reply::Pairing {
                    url: p.url.clone(),
                    code: p.code.clone(),
                });
                self.pairing = Some((c, p, Value::Null));
            }
            Job::PairPoll => {
                if let Some((c, p, approval)) = self.pairing.as_mut() {
                    if approval.is_null() {
                        if let Some(a) = c.poll_pairing(p)? {
                            *approval = a;
                            emit(Reply::PairApproved);
                        }
                    }
                }
            }
            Job::PairFinish { password } => {
                let (mut c, p, approval) = self.pairing.take().context("No pairing in progress")?;
                let guard = self.claim_journal()?;
                c.finish_pairing(&p, &approval, &password)?;
                guard.attach(&mut c);
                c.publish_device()?;
                guard.save(&c)?;
                c.complete_pairing(&p)?;
                self.finish_device(c, guard, emit)?;
            }
            Job::People { sync } => {
                let c = self.c()?;
                if sync {
                    c.sync_contacts()?;
                }
                let contacts = c.contacts_list()?;
                let connections = c.get("/connections")?;
                // Close friends live in the account's encrypted list, not on the server.
                let close_friends = c.close_friends()?;
                let mut close = HashMap::new();
                let members: Vec<Person> = connections["connections"]
                    .as_array()
                    .into_iter()
                    .flatten()
                    .map(|v| {
                        let p = model::person_from_connection(v);
                        if let Some(id) = &p.account_id {
                            close.insert(id.clone(), close_friends.contains(id));
                        }
                        p
                    })
                    .collect();
                let saved: Vec<Person> = contacts
                    .as_array()
                    .into_iter()
                    .flatten()
                    .map(model::person_from_contact)
                    .collect();
                self.close_ids = close;
                self.last.items = saved.len() + members.len();
                emit(Reply::People(model::merge_people(saved, members)));
            }
            Job::Feed { reset } => {
                if reset {
                    self.cursor = None;
                    self.feed_done = false;
                    let c = self.c()?;
                    self.audiences = c.own_audience_kinds().unwrap_or_default();
                }
                if self.feed_done {
                    emit(Reply::Feed {
                        posts: vec![],
                        append: true,
                        more: false,
                    });
                    return Ok(());
                }
                let (cursor, limit) = (self.cursor, self.config.page_size);
                let c = self.c()?;
                let page = c.fetch_feed_page(cursor, limit)?;
                let start = Instant::now();
                let mut views = c.open_posts(&page["posts"])?;
                let decrypt = start.elapsed().as_secs_f64() * 1000.0;
                // Like counts are a nice-to-have: an older server without them still shows posts.
                let _ = c.attach_likes(&mut views);
                let kinds = self.audiences.clone();
                let posts: Vec<Post> = views
                    .iter()
                    .map(|v| model::post_from_view(v, &|epoch| kinds.get(epoch).cloned()))
                    .collect();
                self.cursor = page["next_cursor"].as_i64();
                self.feed_done = self.cursor.is_none();
                self.last.decrypt_ms = Some(decrypt);
                self.last.items = posts.len();
                self.last.unreadable = posts.iter().filter(|p| !p.readable).count();
                emit(Reply::Feed {
                    posts,
                    append: !reset,
                    more: !self.feed_done,
                });
            }
            Job::Comments { post_id } => {
                let c = self.c()?;
                let page = c.fetch_replies_page(&post_id, None, 100)?;
                let start = Instant::now();
                let views = c.open_posts(&page["replies"])?;
                self.last.decrypt_ms = Some(start.elapsed().as_secs_f64() * 1000.0);
                let mut comments: Vec<_> = views.iter().map(model::comment_from_view).collect();
                comments.reverse();
                self.last.items = comments.len();
                emit(Reply::Comments { post_id, comments });
            }
            Job::Publish {
                text,
                audience,
                parent,
                location,
            } => {
                let c = self.c()?;
                c.post_with_location(&text, &audience, parent.as_deref(), location)?;
                emit(Reply::Status(if parent.is_some() {
                    "Comment posted".into()
                } else {
                    "Posted".into()
                }));
                match parent {
                    Some(post_id) => return self.run(Job::Comments { post_id }, emit),
                    None => return self.run(Job::Feed { reset: true }, emit),
                }
            }
            Job::Like { post_id, like } => {
                self.c()?.like(&post_id, like)?;
            }
            Job::Follow { account_id } => {
                self.c()?.follow(&account_id)?;
                emit(Reply::Status("Following".into()));
            }
            Job::Meet { account_id } => {
                self.c()?.request_connection(&account_id, None)?;
                emit(Reply::Status("“We've met” request sent".into()));
            }
            Job::SetRelation { person, close } => {
                if let Some(id) = &person.contact_id {
                    let mut edit = Edit::default();
                    edit.fields.insert(
                        "relationship".into(),
                        json!(if close { "close_friend" } else { "met" }),
                    );
                    let c = self.c()?;
                    c.contact_edit(Some(id), edit, None, false)?;
                    c.sync_contacts()?;
                }
                if let Some(account) = &person.account_id {
                    // Moving someone out of close friends rotates the close-friends key.
                    self.c()?.set_close(account, close, false)?;
                }
                emit(Reply::Status(if close {
                    "Marked as close friend".into()
                } else {
                    "Marked as met".into()
                }));
                return self.run(Job::People { sync: false }, emit);
            }
            Job::SaveContact(form) => {
                let mut edit = Edit::default();
                edit.fields.insert("name".into(), json!(form.name));
                edit.fields.insert(
                    "relationship".into(),
                    json!(if form.close { "close_friend" } else { "met" }),
                );
                if let Some(p) = form.phone.filter(|p| !p.trim().is_empty()) {
                    edit.fields.insert("phone".into(), json!(p.trim()));
                }
                if let Some(m) = form.met.filter(|m| !m.trim().is_empty()) {
                    edit.fields
                        .insert("met".into(), json!({"name":m.trim(),"source":"typed"}));
                }
                if !form.home_cities.is_empty() {
                    edit.fields.insert(
                        "home_cities".into(),
                        json!(form
                            .home_cities
                            .iter()
                            .map(|c| json!({"name":c}))
                            .collect::<Vec<_>>()),
                    );
                }
                edit.add_accounts = form.accounts;
                let c = self.c()?;
                c.contact_edit(None, edit, None, false)?;
                let synced = c.sync_contacts();
                emit(Reply::Status(match synced {
                    Ok(_) => "Contact saved and synced".into(),
                    Err(_) => {
                        "Contact saved on this device; it will sync when the server is reachable"
                            .into()
                    }
                }));
                return self.run(Job::People { sync: false }, emit);
            }
            Job::Events => {
                let r = self.c()?.events()?;
                let events: Vec<Event> = r
                    .as_array()
                    .into_iter()
                    .flatten()
                    .map(model::event_from_api)
                    .collect();
                self.last.items = events.len();
                emit(Reply::Events(events));
            }
            Job::JoinEvent { event_id } => {
                self.c()?.join_event(&event_id)?;
                emit(Reply::Status("You're going".into()));
                return self.run(Job::Events, emit);
            }
            Job::Spaces => {
                let r = self.c()?.spaces(None)?;
                let spaces: Vec<Space> = r
                    .as_array()
                    .into_iter()
                    .flatten()
                    .map(model::space_from_api)
                    .collect();
                self.last.items = spaces.len();
                emit(Reply::Spaces(spaces));
            }
            Job::SaveSpace { space_id, save } => {
                self.c()?.save_space(&space_id, save)?;
                return self.run(Job::Spaces, emit);
            }
            Job::Chats => {
                let me = self.me();
                let c = self.c()?;
                let list = c.get("/chats")?;
                let mut chats = vec![];
                for row in list["chats"].as_array().into_iter().flatten() {
                    let Some(id) = row["id"].as_str() else {
                        continue;
                    };
                    let detail = c.get(&format!("/chats/{id}")).unwrap_or(Value::Null);
                    let members: Vec<String> = detail["members"]
                        .as_array()
                        .into_iter()
                        .flatten()
                        .filter_map(|m| m["username"].as_str().map(String::from))
                        .filter(|u| *u != me)
                        .collect();
                    let messages: Vec<model::Message> = c.state["history"][id]
                        .as_array()
                        .into_iter()
                        .flatten()
                        .map(|m| model::message_from_history(m, &me))
                        .collect();
                    chats.push(Chat {
                        id: id.into(),
                        title: if members.is_empty() {
                            "Just you".into()
                        } else {
                            members.join(", ")
                        },
                        members,
                        unread: 0,
                        last_at: messages.last().and_then(|m| m.created_at),
                        messages,
                    });
                }
                self.last.items = chats.len();
                emit(Reply::Chats(chats));
            }
            Job::OpenChat { chat_id } => {
                let me = self.me();
                let c = self.c()?;
                let start = Instant::now();
                c.sync_chat(&chat_id)?;
                let history = c.history(&chat_id)?;
                self.last.decrypt_ms = Some(start.elapsed().as_secs_f64() * 1000.0);
                let messages: Vec<model::Message> = history
                    .as_array()
                    .into_iter()
                    .flatten()
                    .map(|m| model::message_from_history(m, &me))
                    .collect();
                self.last.items = messages.len();
                emit(Reply::Chat(Chat {
                    id: chat_id,
                    title: String::new(),
                    members: vec![],
                    unread: 0,
                    last_at: messages.last().and_then(|m| m.created_at),
                    messages,
                }));
            }
            Job::SendChat { chat_id, text } => {
                self.c()?.send_chat(&chat_id, &text)?;
                return self.run(Job::OpenChat { chat_id }, emit);
            }
            Job::NewChat { account_ids } => {
                let id = self.c()?.create_chat(&account_ids)?;
                self.run(Job::Chats, emit)?;
                return self.run(Job::OpenChat { chat_id: id }, emit);
            }
            Job::Logout => {
                if let Some(c) = self.client.as_mut() {
                    let _ = c.post_json("/auth/logout", json!({}));
                    c.journal = None;
                }
                self.client = None;
                // Private data at rest: signing out removes this device's journal and media cache.
                if let Some(guard) = self.guard.take() {
                    let _ = guard.wipe();
                }
                emit(Reply::Auth(Auth::Locked {
                    path: self.store().path.display().to_string(),
                }));
            }
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn stats_diff() {
        let mut a = NetStats {
            requests: 2,
            ..Default::default()
        };
        a.routes.insert("GET /feed".into(), (2, 10.0));
        let mut b = a.clone();
        b.requests = 5;
        b.net_ms = 30.0;
        b.routes.insert("GET /feed".into(), (4, 25.0));
        b.routes.insert("GET /x".into(), (1, 5.0));
        let d = b.since(&a);
        assert_eq!(d.requests, 3);
        assert_eq!(d.routes["GET /feed"], (2, 15.0));
        assert_eq!(d.routes.len(), 2);
    }
    #[test]
    fn labels() {
        assert_eq!(job_label(&Job::Feed { reset: true }), "Feed");
        assert_eq!(job_label(&Job::Init), "Init");
    }
}
