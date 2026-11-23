//! UI state and input handling. `Ui` never performs I/O: keys and core replies change state
//! and return `Effect`s that the runtime carries out (the OpenMates TUI's pattern), so tests
//! drive it directly with key events and replies.
use crate::{
    input::Input,
    model::{self, Chat, Event, Person, Post, Relation, Space},
    theme::Theme,
    worker::{Auth, Job, NetStats, NewContact, Reply, Timing},
};
use crossterm::event::{KeyCode, KeyEvent, KeyEventKind, KeyModifiers};
use serde_json::Value;
use socialhub_client_core::{
    grouping::{self, Group, ListSection, Placed},
    links,
};
use std::collections::{HashMap, VecDeque};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Section {
    People,
    Posts,
    Events,
    Spaces,
    Chats,
}
impl Section {
    pub const ALL: [Section; 5] = [
        Section::People,
        Section::Posts,
        Section::Events,
        Section::Spaces,
        Section::Chats,
    ];
    pub fn label(self) -> &'static str {
        match self {
            Section::People => "People",
            Section::Posts => "Posts",
            Section::Events => "Events",
            Section::Spaces => "Spaces",
            Section::Chats => "Chats",
        }
    }
    pub fn index(self) -> usize {
        Self::ALL.iter().position(|s| *s == self).unwrap_or(0)
    }
    fn load(self) -> Job {
        match self {
            Section::People => Job::People { sync: true },
            Section::Posts => Job::Feed { reset: true },
            Section::Events => Job::Events,
            Section::Spaces => Job::Spaces,
            Section::Chats => Job::Chats,
        }
    }
}

#[derive(Debug, PartialEq)]
pub enum Effect {
    Job(Job),
    Quit,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum AuthMode {
    Unlock,
    Login,
    Signup,
    Pair,
}
impl AuthMode {
    pub fn label(self) -> &'static str {
        match self {
            AuthMode::Unlock => "Unlock",
            AuthMode::Login => "Log in",
            AuthMode::Signup => "Sign up",
            AuthMode::Pair => "Pair this device",
        }
    }
}

#[derive(Clone, Debug, PartialEq)]
pub struct Field {
    pub label: &'static str,
    pub input: Input,
    pub hint: Option<String>,
}
impl Field {
    fn text(label: &'static str, value: &str) -> Self {
        Self {
            label,
            input: Input::new(value),
            hint: None,
        }
    }
    fn secret(label: &'static str) -> Self {
        Self {
            label,
            input: Input::secret(),
            hint: None,
        }
    }
}

/// Login, signup and pairing screens.
#[derive(Clone, Debug, PartialEq)]
pub struct AuthState {
    pub mode: AuthMode,
    pub modes: Vec<AuthMode>,
    pub fields: Vec<Field>,
    /// 0 = the mode row, 1.. = fields, last = submit button.
    pub focus: usize,
    pub busy: bool,
    pub verification_id: Option<String>,
    pub pairing: Option<(String, String)>,
    pub pair_approved: bool,
    pub locked_path: Option<String>,
}

#[derive(Clone, Debug, PartialEq)]
pub enum Detail {
    Person(String),
    Post(String),
    Event(String),
    Space(String),
    Chat(String),
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Focus {
    List,
    Detail,
    Composer,
}

#[derive(Clone, Debug, PartialEq)]
pub struct ContactFormState {
    pub fields: Vec<Field>,
    pub focus: usize,
    pub accounts: Vec<Value>,
    pub close: bool,
    pub detected: Option<String>,
    pub error: Option<String>,
}
pub const CONTACT_LINK: usize = 0;
pub const CONTACT_SUBMIT_ROW: usize = 6;

#[derive(Clone, Debug, PartialEq)]
pub struct ComposeState {
    pub text: Input,
    pub audience: usize,
    pub location: Input,
    pub focus: usize,
    pub error: Option<String>,
}
pub const AUDIENCES: [(&str, &str); 3] = [
    ("public", "Public"),
    ("met", "People I've met"),
    ("close", "Close friends"),
];

#[derive(Clone, Debug, PartialEq)]
pub struct NewChatState {
    pub selected: Vec<String>,
    pub cursor: usize,
}

#[derive(Clone, Debug, PartialEq)]
pub enum Overlay {
    Help,
    AddContact(ContactFormState),
    Compose(ComposeState),
    NewChat(NewChatState),
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum PostSort {
    Nearby,
    Newest,
}

pub struct Ui {
    pub theme: Theme,
    pub signed_in: bool,
    pub auth: AuthState,
    pub api_url: String,
    pub username: String,
    pub account_id: String,
    pub here: String,
    pub section: Section,
    pub people: Vec<Person>,
    pub posts: Vec<Post>,
    pub events: Vec<Event>,
    pub spaces: Vec<Space>,
    pub chats: Vec<Chat>,
    pub post_sort: PostSort,
    pub feed_more: bool,
    pub feed_pages: usize,
    pub loading: HashMap<&'static str, bool>,
    pub unavailable: Vec<String>,
    pub groups: [Vec<Group>; 5],
    pub selected: [usize; 5],
    pub detail: Option<Detail>,
    pub focus: Focus,
    pub composer: Input,
    pub overlay: Option<Overlay>,
    pub debug: bool,
    pub timings: VecDeque<Timing>,
    pub totals: NetStats,
    pub status: Option<(String, bool)>,
    pub now: i64,
    pub offset: i64,
    /// Grid columns per section from the last draw (navigation uses them).
    pub columns: [usize; 5],
    pub scroll: [u32; 5],
    pub wide: bool,
    pub filter: Option<Input>,
    pub filter_editing: bool,
    pub pending_jobs: usize,
    pub last_poll: i64,
}

impl Ui {
    pub fn new(theme: Theme, api_url: &str, here: &str) -> Self {
        Self {
            theme,
            signed_in: false,
            auth: AuthState {
                mode: AuthMode::Login,
                modes: vec![AuthMode::Login, AuthMode::Signup, AuthMode::Pair],
                fields: vec![],
                focus: 1,
                busy: true,
                verification_id: None,
                pairing: None,
                pair_approved: false,
                locked_path: None,
            },
            api_url: api_url.into(),
            username: String::new(),
            account_id: String::new(),
            here: here.into(),
            section: Section::People,
            people: vec![],
            posts: vec![],
            events: vec![],
            spaces: vec![],
            chats: vec![],
            post_sort: PostSort::Nearby,
            feed_more: false,
            feed_pages: 0,
            loading: HashMap::new(),
            unavailable: vec![],
            groups: Default::default(),
            selected: [0; 5],
            detail: None,
            focus: Focus::List,
            composer: Input::default(),
            overlay: None,
            debug: false,
            timings: VecDeque::new(),
            totals: NetStats::default(),
            status: None,
            now: model::now_unix(),
            offset: 0,
            columns: [1; 5],
            scroll: [0; 5],
            wide: true,
            filter: None,
            filter_editing: false,
            pending_jobs: 0,
            last_poll: 0,
        }
        .with_auth_mode(AuthMode::Login)
    }

    fn with_auth_mode(mut self, mode: AuthMode) -> Self {
        self.set_auth_mode(mode);
        self
    }

    pub fn set_auth_mode(&mut self, mode: AuthMode) {
        let api = self.api_url.clone();
        self.auth.mode = mode;
        self.auth.fields = match mode {
            AuthMode::Unlock => vec![Field::secret("Password")],
            // A new device needs an emailed code before the server releases the key material
            // (or pair it from a signed-in device instead).
            AuthMode::Login if self.auth.verification_id.is_some() => vec![
                Field::text("Server", &api),
                Field::text("Email", ""),
                Field::text("Email code", ""),
                Field::secret("Password"),
            ],
            AuthMode::Login => vec![Field::text("Server", &api), Field::text("Email", "")],
            AuthMode::Signup if self.auth.verification_id.is_some() => vec![
                Field::text("Server", &api),
                Field::text("Email", ""),
                Field::text("Username", ""),
                Field::secret("Password"),
                Field::secret("Confirm password"),
                Field::text("Email code", ""),
            ],
            AuthMode::Signup => vec![Field::text("Server", &api), Field::text("Email", "")],
            AuthMode::Pair if self.auth.pair_approved => vec![
                Field::secret("New local password"),
                Field::secret("Confirm password"),
            ],
            AuthMode::Pair => vec![Field::text("Server", &api)],
        };
        self.auth.focus = if mode == AuthMode::Unlock {
            1
        } else {
            2.min(self.auth.fields.len())
        };
    }

    pub fn status(&mut self, text: impl Into<String>) {
        self.status = Some((text.into(), false));
    }
    pub fn error(&mut self, text: impl Into<String>) {
        self.status = Some((text.into(), true));
    }

    fn job(&mut self, job: Job) -> Effect {
        self.pending_jobs += 1;
        Effect::Job(job)
    }

    // ----- data → groups --------------------------------------------------------------------

    /// The name you saved for a member, else their username (web: contact names first).
    pub fn name_for(&self, account_id: &str, username: &str) -> String {
        if account_id == self.account_id {
            return username.to_string();
        }
        self.people
            .iter()
            .find(|p| p.account_id.as_deref() == Some(account_id))
            .map(|p| p.name.clone())
            .unwrap_or_else(|| username.to_string())
    }

    pub fn relation_of(&self, account_id: &str) -> Relation {
        if account_id == self.account_id {
            return Relation::You;
        }
        self.people
            .iter()
            .find(|p| p.account_id.as_deref() == Some(account_id))
            .map(|p| p.relation)
            .unwrap_or(Relation::Met)
    }

    fn filtered(&self, text: &str) -> bool {
        match &self.filter {
            Some(f) if !f.is_empty() => text.to_lowercase().contains(&f.value.to_lowercase()),
            _ => true,
        }
    }

    /// Recompute the grouping of one section (after data or sort changes).
    pub fn regroup(&mut self, section: Section) {
        let here = self.here.clone();
        let groups = match section {
            Section::People => {
                let keep: Vec<usize> = (0..self.people.len())
                    .filter(|&i| self.filtered(&self.people[i].name))
                    .collect();
                let places: Vec<Placed> = keep.iter().map(|&i| self.people[i].placed()).collect();
                let tiers: Vec<_> = keep
                    .iter()
                    .map(|&i| self.people[i].relation.tier())
                    .collect();
                remap(
                    grouping::group_by_place(
                        ListSection::People,
                        &places,
                        &here,
                        &|_| "Location not shared".into(),
                        Some(&tiers),
                    ),
                    &keep,
                )
            }
            Section::Posts => {
                let keep: Vec<usize> = (0..self.posts.len())
                    .filter(|&i| {
                        self.filtered(&format!("{} {}", self.posts[i].author, self.posts[i].text))
                    })
                    .collect();
                match self.post_sort {
                    PostSort::Newest => {
                        let times: Vec<_> =
                            keep.iter().map(|&i| self.posts[i].created_at).collect();
                        remap(
                            grouping::group_by_newest(&times, self.now, self.offset),
                            &keep,
                        )
                    }
                    PostSort::Nearby => {
                        let places: Vec<Placed> = keep
                            .iter()
                            .map(|&i| Placed {
                                city: self.posts[i]
                                    .location
                                    .clone()
                                    .filter(|_| self.posts[i].point.is_none()),
                                point: self.posts[i].point,
                            })
                            .collect();
                        let tiers: Vec<_> = keep
                            .iter()
                            .map(|&i| self.relation_of(&self.posts[i].author_id).tier())
                            .collect();
                        remap(
                            grouping::group_by_place(
                                ListSection::Posts,
                                &places,
                                &here,
                                &|_| "Location not shared".into(),
                                Some(&tiers),
                            ),
                            &keep,
                        )
                    }
                }
            }
            Section::Events => {
                let keep: Vec<usize> = (0..self.events.len())
                    .filter(|&i| self.filtered(&self.events[i].title))
                    .collect();
                let places: Vec<Placed> = keep
                    .iter()
                    .map(|&i| Placed {
                        city: self.events[i].city.clone(),
                        point: self.events[i].point,
                    })
                    .collect();
                if places.iter().all(|p| p.city.is_none() && p.point.is_none()) {
                    let times: Vec<_> = keep.iter().map(|&i| self.events[i].starts_at).collect();
                    remap(
                        grouping::group_by_upcoming(&times, self.now, self.offset),
                        &keep,
                    )
                } else {
                    remap(
                        grouping::group_by_place(
                            ListSection::Events,
                            &places,
                            &here,
                            &|_| "Online or location to be announced".into(),
                            None,
                        ),
                        &keep,
                    )
                }
            }
            Section::Spaces => {
                let keep: Vec<usize> = (0..self.spaces.len())
                    .filter(|&i| self.filtered(&self.spaces[i].title))
                    .collect();
                let places: Vec<Placed> = keep
                    .iter()
                    .map(|&i| Placed {
                        city: self.spaces[i].city.clone(),
                        point: self.spaces[i].point,
                    })
                    .collect();
                remap(
                    grouping::group_by_place(
                        ListSection::Spaces,
                        &places,
                        &here,
                        &|_| "Elsewhere".into(),
                        None,
                    ),
                    &keep,
                )
            }
            Section::Chats => {
                let keep: Vec<usize> = (0..self.chats.len())
                    .filter(|&i| self.filtered(&self.chats[i].title))
                    .collect();
                let times: Vec<_> = keep.iter().map(|&i| self.chats[i].last_at).collect();
                remap(grouping::group_chats(&times, self.now), &keep)
            }
        };
        let i = section.index();
        self.groups[i] = groups;
        let total = self.order(section).len();
        if self.selected[i] >= total {
            self.selected[i] = total.saturating_sub(1);
        }
    }

    /// Display order of a section: item indices in group order.
    pub fn order(&self, section: Section) -> Vec<usize> {
        self.groups[section.index()]
            .iter()
            .flat_map(|g| g.items.iter().copied())
            .collect()
    }

    /// Item index under the cursor in the current section.
    pub fn current(&self) -> Option<usize> {
        self.order(self.section)
            .get(self.selected[self.section.index()])
            .copied()
    }

    fn detail_for(&self, section: Section, index: usize) -> Option<Detail> {
        Some(match section {
            Section::People => Detail::Person(self.people.get(index)?.key.clone()),
            Section::Posts => Detail::Post(self.posts.get(index)?.id.clone()),
            Section::Events => Detail::Event(self.events.get(index)?.id.clone()),
            Section::Spaces => Detail::Space(self.spaces.get(index)?.id.clone()),
            Section::Chats => Detail::Chat(self.chats.get(index)?.id.clone()),
        })
    }

    pub fn detail_person(&self) -> Option<&Person> {
        match &self.detail {
            Some(Detail::Person(k)) => self.people.iter().find(|p| &p.key == k),
            _ => None,
        }
    }
    pub fn detail_post(&self) -> Option<&Post> {
        match &self.detail {
            Some(Detail::Post(id)) => self.posts.iter().find(|p| &p.id == id),
            _ => None,
        }
    }
    pub fn detail_event(&self) -> Option<&Event> {
        match &self.detail {
            Some(Detail::Event(id)) => self.events.iter().find(|p| &p.id == id),
            _ => None,
        }
    }
    pub fn detail_space(&self) -> Option<&Space> {
        match &self.detail {
            Some(Detail::Space(id)) => self.spaces.iter().find(|p| &p.id == id),
            _ => None,
        }
    }
    pub fn detail_chat(&self) -> Option<&Chat> {
        match &self.detail {
            Some(Detail::Chat(id)) => self.chats.iter().find(|p| &p.id == id),
            _ => None,
        }
    }

    // ----- replies ----------------------------------------------------------------------------

    pub fn apply(&mut self, reply: Reply) -> Vec<Effect> {
        let mut fx = vec![];
        match reply {
            Reply::Auth(auth) => {
                self.signed_in = false;
                self.auth.busy = false;
                match auth {
                    Auth::Locked { path } => {
                        self.auth.locked_path = Some(path);
                        self.auth.modes = vec![AuthMode::Unlock];
                        self.set_auth_mode(AuthMode::Unlock);
                    }
                    Auth::SignedOut => {
                        self.auth.modes = vec![AuthMode::Login, AuthMode::Signup, AuthMode::Pair];
                        self.set_auth_mode(AuthMode::Login);
                    }
                }
            }
            Reply::SignedIn {
                username,
                account_id,
            } => {
                self.signed_in = true;
                self.auth.busy = false;
                self.username = username;
                self.account_id = account_id;
                self.status(format!("Signed in as @{}", self.username));
                // People first (relationships drive post grouping), then the rest.
                for s in Section::ALL {
                    self.loading.insert(s.label(), true);
                    fx.push(self.job(s.load()));
                }
            }
            Reply::CodeSent {
                verification_id,
                delivery,
            } => {
                self.auth.busy = false;
                let (server, email) = (
                    self.auth.fields[0].input.value.clone(),
                    self.auth.fields[1].input.value.clone(),
                );
                self.auth.verification_id = Some(verification_id);
                let mode = self.auth.mode;
                self.set_auth_mode(mode);
                self.auth.fields[0].input = Input::new(&server);
                self.auth.fields[1].input = Input::new(&email);
                // The first field after the email: "Email code" (login) or "Username" (signup).
                self.auth.focus = 3;
                self.status(if delivery == "development_mailbox" {
                    "Code written to the server's .local/development-mailbox".to_string()
                } else {
                    "We emailed you a 6-digit code".to_string()
                });
            }
            Reply::Pairing { url, code } => {
                self.auth.busy = false;
                self.auth.pairing = Some((url, code));
                self.status("Open the link on a signed-in device and approve this terminal");
            }
            Reply::PairApproved => {
                self.auth.pair_approved = true;
                self.set_auth_mode(AuthMode::Pair);
                self.auth.focus = 1;
                self.status("Approved. Choose a password for this device's local journal");
            }
            Reply::People(people) => {
                self.people = people;
                self.loading.insert("People", false);
                self.regroup(Section::People);
                self.regroup(Section::Posts);
            }
            Reply::Feed {
                posts,
                append,
                more,
            } => {
                if append {
                    let known: std::collections::HashSet<String> =
                        self.posts.iter().map(|p| p.id.clone()).collect();
                    self.posts
                        .extend(posts.into_iter().filter(|p| !known.contains(&p.id)));
                    self.feed_pages += 1;
                } else {
                    self.posts = posts;
                    self.feed_pages = 1;
                }
                self.feed_more = more;
                self.loading.insert("Posts", false);
                self.regroup(Section::Posts);
            }
            Reply::Comments { post_id, comments } => {
                if let Some(p) = self.posts.iter_mut().find(|p| p.id == post_id) {
                    p.comments = comments;
                    p.comments_loaded = true;
                }
            }
            Reply::Events(events) => {
                self.events = events;
                self.loading.insert("Events", false);
                self.regroup(Section::Events);
            }
            Reply::Spaces(spaces) => {
                self.spaces = spaces;
                self.loading.insert("Spaces", false);
                self.regroup(Section::Spaces);
            }
            Reply::Chats(chats) => {
                // Keep already-opened histories when the list refreshes.
                let old: HashMap<String, Vec<model::Message>> =
                    self.chats.drain(..).map(|c| (c.id, c.messages)).collect();
                self.chats = chats
                    .into_iter()
                    .map(|mut c| {
                        if c.messages.is_empty() {
                            if let Some(m) = old.get(&c.id) {
                                c.messages = m.clone();
                            }
                        }
                        c
                    })
                    .collect();
                self.loading.insert("Chats", false);
                self.regroup(Section::Chats);
            }
            Reply::Chat(chat) => {
                match self.chats.iter_mut().find(|c| c.id == chat.id) {
                    Some(c) => {
                        c.messages = chat.messages;
                        c.last_at = chat.last_at;
                        c.unread = 0;
                    }
                    None => self.chats.push(chat),
                }
                self.regroup(Section::Chats);
            }
            Reply::Unavailable { feature } => {
                let section = match feature.as_str() {
                    "Spaces" | "SaveSpace" => Some("Spaces"),
                    "Events" | "JoinEvent" => Some("Events"),
                    _ => None,
                };
                if let Some(s) = section {
                    self.loading.insert(s, false);
                    if !self.unavailable.iter().any(|u| u == s) {
                        self.unavailable.push(s.into());
                    }
                } else {
                    self.error(format!("{feature}: not available on this server"));
                }
            }
            Reply::Status(text) => self.status(text),
            Reply::Error { job, message } => {
                self.auth.busy = false;
                self.totals.errors += 1;
                for s in Section::ALL {
                    if job == format!("{:?}", s.load()) {
                        self.loading.insert(s.label(), false);
                    }
                }
                self.error(format!("{job}: {message}"));
            }
            Reply::Timing(t) => {
                self.pending_jobs = self.pending_jobs.saturating_sub(1);
                self.totals.requests += t.net.requests;
                self.totals.bytes += t.net.bytes;
                self.totals.errors += t.net.errors;
                self.totals.net_ms += t.net.net_ms;
                for (route, (n, ms)) in &t.net.routes {
                    let e = self.totals.routes.entry(route.clone()).or_default();
                    e.0 += n;
                    e.1 += ms;
                }
                self.timings.push_front(t);
                self.timings.truncate(50);
            }
        }
        fx
    }

    /// Periodic work: pairing polls every 2 s.
    pub fn tick(&mut self, now: i64) -> Vec<Effect> {
        self.now = now;
        let mut fx = vec![];
        if !self.signed_in
            && self.auth.mode == AuthMode::Pair
            && self.auth.pairing.is_some()
            && !self.auth.pair_approved
            && now - self.last_poll >= 2
        {
            self.last_poll = now;
            fx.push(Effect::Job(Job::PairPoll));
        }
        fx
    }

    pub fn paste(&mut self, text: &str) -> Vec<Effect> {
        let single = text.replace(['\r', '\n'], " ");
        if !self.signed_in {
            if let Some(f) = self.auth.fields.get_mut(self.auth.focus.wrapping_sub(1)) {
                f.input.insert(single.trim());
            }
            return vec![];
        }
        match &mut self.overlay {
            Some(Overlay::AddContact(form)) => {
                if let Some(f) = form.fields.get_mut(form.focus) {
                    f.input.insert(single.trim());
                }
                self.detect_link();
            }
            Some(Overlay::Compose(c)) => match c.focus {
                0 => c.text.insert(text),
                2 => c.location.insert(single.trim()),
                _ => {}
            },
            _ if self.focus == Focus::Composer => self.composer.insert(&single),
            _ if self.filter_editing => {
                if let Some(f) = self.filter.as_mut() {
                    f.insert(&single);
                }
                self.regroup(self.section);
            }
            _ => {}
        }
        vec![]
    }

    // ----- keys -------------------------------------------------------------------------------

    pub fn key(&mut self, key: KeyEvent) -> Vec<Effect> {
        if key.kind == KeyEventKind::Release {
            return vec![];
        }
        let ctrl = key.modifiers.contains(KeyModifiers::CONTROL);
        if ctrl && matches!(key.code, KeyCode::Char('q') | KeyCode::Char('c')) {
            return vec![Effect::Quit];
        }
        if key.code == KeyCode::F(12) || (ctrl && key.code == KeyCode::Char('d')) {
            self.debug = !self.debug;
            return vec![];
        }
        if !self.signed_in {
            return self.auth_key(key);
        }
        if let Some(overlay) = self.overlay.take() {
            return self.overlay_key(overlay, key);
        }
        if self.focus == Focus::Composer {
            return self.composer_key(key);
        }
        if self.filter_editing {
            let f = self.filter.get_or_insert_with(Input::default);
            match key.code {
                KeyCode::Esc => self.filter = None,
                KeyCode::Enter => {
                    if f.is_empty() {
                        self.filter = None;
                    }
                }
                _ => {
                    f.key(key, false);
                    self.regroup(self.section);
                    return vec![];
                }
            }
            self.filter_editing = false;
            self.regroup(self.section);
            return vec![];
        }
        self.main_key(key)
    }

    fn select(&mut self, delta: isize) -> Vec<Effect> {
        let i = self.section.index();
        let total = self.order(self.section).len();
        if total == 0 {
            return vec![];
        }
        let next = (self.selected[i] as isize + delta).clamp(0, total as isize - 1) as usize;
        self.selected[i] = next;
        if self.detail.is_some() && self.wide {
            self.open_current(false);
        }
        self.maybe_more()
    }

    /// Grid navigation: up/down move a row within groups, jumping between groups.
    fn select_row(&mut self, down: bool) -> Vec<Effect> {
        let i = self.section.index();
        let cols = self.columns[i].max(1);
        let sizes: Vec<usize> = self.groups[i].iter().map(|g| g.items.len()).collect();
        let next = grid_move(&sizes, self.selected[i], cols, down);
        self.selected[i] = next;
        if self.detail.is_some() && self.wide {
            self.open_current(false);
        }
        self.maybe_more()
    }

    /// Infinite scroll: near the end of the loaded feed, fetch the next page.
    fn maybe_more(&mut self) -> Vec<Effect> {
        if self.section == Section::Posts
            && self.feed_more
            && !self.loading.get("Posts").copied().unwrap_or(false)
        {
            let total = self.order(Section::Posts).len();
            if self.selected[1] + 5 >= total {
                self.loading.insert("Posts", true);
                return vec![self.job(Job::Feed { reset: false })];
            }
        }
        vec![]
    }

    fn open_current(&mut self, focus: bool) -> Vec<Effect> {
        let Some(index) = self.current() else {
            return vec![];
        };
        self.detail = self.detail_for(self.section, index);
        if focus {
            self.focus = Focus::Detail;
        }
        let mut fx = vec![];
        match self.section {
            Section::Posts => {
                if let Some(p) = self.posts.get(index) {
                    if !p.comments_loaded && p.readable {
                        let id = p.id.clone();
                        fx.push(self.job(Job::Comments { post_id: id }));
                    }
                }
            }
            Section::Chats if focus => {
                if let Some(c) = self.chats.get(index) {
                    let id = c.id.clone();
                    fx.push(self.job(Job::OpenChat { chat_id: id }));
                    self.focus = Focus::Composer;
                }
            }
            _ => {}
        }
        fx
    }

    fn switch(&mut self, section: Section) -> Vec<Effect> {
        self.section = section;
        self.detail = None;
        self.focus = Focus::List;
        if self.filter.take().is_some() {
            for s in Section::ALL {
                self.regroup(s);
            }
        }
        self.filter_editing = false;
        vec![]
    }

    fn main_key(&mut self, key: KeyEvent) -> Vec<Effect> {
        let shift = key.modifiers.contains(KeyModifiers::SHIFT);
        match key.code {
            KeyCode::Char(c @ '1'..='5') => {
                return self.switch(Section::ALL[(c as u8 - b'1') as usize]);
            }
            KeyCode::Tab => {
                let next = (self.section.index() + 1) % 5;
                return self.switch(Section::ALL[next]);
            }
            KeyCode::BackTab => {
                let next = (self.section.index() + 4) % 5;
                return self.switch(Section::ALL[next]);
            }
            KeyCode::Char('q') => return vec![Effect::Quit],
            KeyCode::Char('?') | KeyCode::F(1) => {
                self.overlay = Some(Overlay::Help);
                return vec![];
            }
            KeyCode::Char('D') => {
                self.debug = !self.debug;
                return vec![];
            }
            KeyCode::Char('p') => {
                self.theme =
                    Theme::new(self.theme.palette.next(), self.theme.dark, self.theme.mode);
                self.status(format!("Palette: {}", self.theme.palette.label()));
                return vec![];
            }
            KeyCode::Char('t') => {
                self.theme = Theme::new(self.theme.palette, !self.theme.dark, self.theme.mode);
                return vec![];
            }
            KeyCode::Char('/') => {
                self.filter.get_or_insert_with(Input::default);
                self.filter_editing = true;
                return vec![];
            }
            KeyCode::Char('r') => {
                self.loading.insert(self.section.label(), true);
                let job = self.section.load();
                return vec![self.job(job)];
            }
            KeyCode::Char('+') | KeyCode::Char('a') => {
                self.overlay = Some(Overlay::AddContact(new_contact_form()));
                return vec![];
            }
            KeyCode::Char('L') if self.section == Section::Posts && self.feed_more => {
                self.loading.insert("Posts", true);
                return vec![self.job(Job::Feed { reset: false })];
            }
            KeyCode::Char('s') if self.section == Section::Posts && self.detail.is_none() => {
                self.post_sort = match self.post_sort {
                    PostSort::Nearby => PostSort::Newest,
                    PostSort::Newest => PostSort::Nearby,
                };
                self.regroup(Section::Posts);
                return vec![];
            }
            KeyCode::Char('n') => match self.section {
                Section::Posts => {
                    self.overlay = Some(Overlay::Compose(ComposeState {
                        text: Input::default(),
                        audience: 1,
                        location: Input::new(&self.here),
                        focus: 0,
                        error: None,
                    }));
                    return vec![];
                }
                Section::Chats => {
                    self.overlay = Some(Overlay::NewChat(NewChatState {
                        selected: vec![],
                        cursor: 0,
                    }));
                    return vec![];
                }
                _ => {}
            },
            KeyCode::Esc | KeyCode::Backspace => {
                if self.detail.is_some() {
                    self.detail = None;
                    self.focus = Focus::List;
                } else if self.filter.is_some() {
                    self.filter = None;
                    self.regroup(self.section);
                }
                return vec![];
            }
            KeyCode::Enter => return self.open_current(true),
            KeyCode::Right | KeyCode::Char('l')
                if self.section != Section::People && self.detail.is_none() =>
            {
                return self.open_current(true);
            }
            KeyCode::Down | KeyCode::Char('j') => {
                return if self.columns[self.section.index()] > 1 {
                    self.select_row(true)
                } else {
                    self.select(1)
                };
            }
            KeyCode::Up | KeyCode::Char('k') => {
                return if self.columns[self.section.index()] > 1 {
                    self.select_row(false)
                } else {
                    self.select(-1)
                };
            }
            KeyCode::Right | KeyCode::Char('l') => return self.select(1),
            KeyCode::Left | KeyCode::Char('h') => {
                if self.columns[self.section.index()] > 1 {
                    return self.select(-1);
                }
                self.detail = None;
                self.focus = Focus::List;
                return vec![];
            }
            KeyCode::PageDown => return self.select(10),
            KeyCode::PageUp => return self.select(-10),
            KeyCode::Home | KeyCode::Char('g') if !shift && self.detail.is_none() => {
                self.selected[self.section.index()] = 0;
                return vec![];
            }
            KeyCode::End | KeyCode::Char('G') => {
                let total = self.order(self.section).len();
                self.selected[self.section.index()] = total.saturating_sub(1);
                return self.maybe_more();
            }
            _ => {}
        }
        self.action_key(key)
    }

    /// Actions on the selected item or open detail (the web's buttons).
    fn action_key(&mut self, key: KeyEvent) -> Vec<Effect> {
        let KeyCode::Char(c) = key.code else {
            return vec![];
        };
        match self.section {
            Section::People => {
                let person = match self.detail_person() {
                    Some(p) => Some(p.clone()),
                    None => self.current().and_then(|i| self.people.get(i).cloned()),
                };
                let Some(p) = person else { return vec![] };
                match c {
                    'f' => {
                        match &p.account_id {
                            Some(id) => vec![self.job(Job::Follow {
                                account_id: id.clone(),
                            })],
                            None => {
                                self.status("Follow works for SocialHub members; invite this contact first (i)");
                                vec![]
                            }
                        }
                    }
                    'm' => self.message(&p),
                    'w' => match &p.account_id {
                        Some(id) => vec![self.job(Job::Meet {
                            account_id: id.clone(),
                        })],
                        None => vec![],
                    },
                    'c' => {
                        let close = p.relation != Relation::Close;
                        vec![self.job(Job::SetRelation {
                            person: Box::new(p),
                            close,
                        })]
                    }
                    'i' => {
                        self.status(format!(
                            "Invite {}: share {}/#signup with them{}",
                            p.name,
                            self.api_url,
                            p.preferred
                                .as_ref()
                                .map(|m| format!(" via {m}"))
                                .unwrap_or_default()
                        ));
                        vec![]
                    }
                    _ => vec![],
                }
            }
            Section::Posts => {
                let Some(id) = (match self.detail_post() {
                    Some(p) => Some(p.id.clone()),
                    None => self
                        .current()
                        .and_then(|i| self.posts.get(i).map(|p| p.id.clone())),
                }) else {
                    return vec![];
                };
                match c {
                    'f' => {
                        let Some(p) = self.posts.iter_mut().find(|p| p.id == id) else {
                            return vec![];
                        };
                        p.liked = !p.liked;
                        if p.liked {
                            p.likes += 1;
                        } else {
                            p.likes = p.likes.saturating_sub(1);
                        }
                        let like = p.liked;
                        vec![self.job(Job::Like { post_id: id, like })]
                    }
                    'c' => {
                        let mut fx = vec![];
                        if self.detail.is_none() {
                            fx = self.open_current(true);
                        }
                        self.focus = Focus::Composer;
                        fx
                    }
                    _ => vec![],
                }
            }
            Section::Events => {
                let Some(id) = (match self.detail_event() {
                    Some(e) => Some(e.id.clone()),
                    None => self
                        .current()
                        .and_then(|i| self.events.get(i).map(|e| e.id.clone())),
                }) else {
                    return vec![];
                };
                match c {
                    'g' | 'j' => vec![self.job(Job::JoinEvent { event_id: id })],
                    _ => vec![],
                }
            }
            Section::Spaces => {
                let Some(s) = (match self.detail_space() {
                    Some(s) => Some(s.clone()),
                    None => self.current().and_then(|i| self.spaces.get(i).cloned()),
                }) else {
                    return vec![];
                };
                match c {
                    'S' | 'v' => vec![self.job(Job::SaveSpace {
                        space_id: s.id,
                        save: !s.saved,
                    })],
                    _ => vec![],
                }
            }
            Section::Chats => match c {
                'i' if self.detail.is_some() => {
                    self.focus = Focus::Composer;
                    vec![]
                }
                _ => vec![],
            },
        }
    }

    /// Message: an existing chat with this member, a new chat, or their preferred messenger.
    fn message(&mut self, p: &Person) -> Vec<Effect> {
        if let Some(account) = &p.account_id {
            let name = p.username.clone().unwrap_or_default();
            let existing = self
                .chats
                .iter()
                .find(|c| c.members.len() == 1 && c.members[0] == name)
                .map(|c| c.id.clone());
            self.section = Section::Chats;
            self.regroup(Section::Chats);
            return match existing {
                Some(id) => {
                    if let Some(pos) = self
                        .order(Section::Chats)
                        .iter()
                        .position(|&i| self.chats[i].id == id)
                    {
                        self.selected[4] = pos;
                    }
                    self.detail = Some(Detail::Chat(id.clone()));
                    self.focus = Focus::Composer;
                    vec![self.job(Job::OpenChat { chat_id: id })]
                }
                None => {
                    self.focus = Focus::Composer;
                    vec![self.job(Job::NewChat {
                        account_ids: vec![account.clone()],
                    })]
                }
            };
        }
        match &p.preferred {
            Some(m) => self.status(format!("Message {} on {m}", p.name)),
            None => self.status(format!(
                "{} has no messenger saved; add a link with e (edit) or invite them",
                p.name
            )),
        }
        vec![]
    }

    fn composer_key(&mut self, key: KeyEvent) -> Vec<Effect> {
        match key.code {
            KeyCode::Esc => {
                self.focus = if self.detail.is_some() {
                    Focus::Detail
                } else {
                    Focus::List
                };
                vec![]
            }
            KeyCode::Enter
                if !key
                    .modifiers
                    .intersects(KeyModifiers::ALT | KeyModifiers::SHIFT) =>
            {
                if self.composer.is_empty() {
                    return vec![];
                }
                match self.detail.clone() {
                    Some(Detail::Chat(chat_id)) => {
                        let text = self.composer.take();
                        let me = self.username.clone();
                        if let Some(c) = self.chats.iter_mut().find(|c| c.id == chat_id) {
                            // Optimistic bubble; the history reload replaces it.
                            c.messages.push(model::Message {
                                id: "sending".into(),
                                author: me,
                                mine: true,
                                text: text.clone(),
                                created_at: Some(self.now),
                            });
                        }
                        vec![self.job(Job::SendChat { chat_id, text })]
                    }
                    Some(Detail::Post(post_id)) => {
                        let text = self.composer.take();
                        let audience = self
                            .posts
                            .iter()
                            .find(|p| p.id == post_id)
                            .map(|p| {
                                if p.audience == "close" {
                                    "close"
                                } else if p.audience == "public" {
                                    "public"
                                } else {
                                    "met"
                                }
                            })
                            .unwrap_or("met")
                            .to_string();
                        vec![self.job(Job::Publish {
                            text,
                            audience,
                            parent: Some(post_id),
                            location: None,
                        })]
                    }
                    _ => vec![],
                }
            }
            _ => {
                self.composer.key(key, true);
                vec![]
            }
        }
    }

    fn detect_link(&mut self) {
        let Some(Overlay::AddContact(form)) = &mut self.overlay else {
            return;
        };
        let raw = form.fields[CONTACT_LINK].input.value.trim().to_string();
        form.detected = if raw.is_empty() {
            None
        } else {
            describe_account(&raw).map(|(_, d)| d).ok()
        };
    }

    fn overlay_key(&mut self, overlay: Overlay, key: KeyEvent) -> Vec<Effect> {
        match overlay {
            Overlay::Help => {
                // Any key closes help.
                vec![]
            }
            Overlay::AddContact(mut form) => {
                // The form handler puts the overlay back unless it closed or submitted.
                let fx = self.contact_form_key(&mut form, key);
                self.detect_link();
                fx
            }
            Overlay::Compose(mut c) => {
                let fx = self.compose_key(&mut c, key);
                if fx.is_empty() && key.code != KeyCode::Esc {
                    self.overlay = Some(Overlay::Compose(c));
                }
                fx
            }
            Overlay::NewChat(mut n) => {
                let members: Vec<(String, String)> = self
                    .people
                    .iter()
                    .filter_map(|p| Some((p.account_id.clone()?, p.name.clone())))
                    .collect();
                match key.code {
                    KeyCode::Esc => return vec![],
                    KeyCode::Down | KeyCode::Char('j') => {
                        n.cursor = (n.cursor + 1).min(members.len().saturating_sub(1))
                    }
                    KeyCode::Up | KeyCode::Char('k') => n.cursor = n.cursor.saturating_sub(1),
                    KeyCode::Char(' ') => {
                        if let Some((id, _)) = members.get(n.cursor) {
                            match n.selected.iter().position(|s| s == id) {
                                Some(i) => {
                                    n.selected.remove(i);
                                }
                                None => n.selected.push(id.clone()),
                            }
                        }
                    }
                    KeyCode::Enter => {
                        let mut ids = n.selected.clone();
                        if ids.is_empty() {
                            if let Some((id, _)) = members.get(n.cursor) {
                                ids.push(id.clone());
                            }
                        }
                        if ids.is_empty() {
                            self.error("Connect with someone first: chats are end-to-end encrypted between members");
                            return vec![];
                        }
                        self.focus = Focus::Composer;
                        return vec![self.job(Job::NewChat { account_ids: ids })];
                    }
                    _ => {}
                }
                self.overlay = Some(Overlay::NewChat(n));
                vec![]
            }
        }
    }

    fn contact_form_key(&mut self, form: &mut ContactFormState, key: KeyEvent) -> Vec<Effect> {
        form.error = None;
        let rows = CONTACT_SUBMIT_ROW + 1;
        match key.code {
            KeyCode::Esc => return vec![],
            KeyCode::Tab | KeyCode::Down => form.focus = (form.focus + 1) % rows,
            KeyCode::BackTab | KeyCode::Up => form.focus = (form.focus + rows - 1) % rows,
            KeyCode::Char(' ') if form.focus == 5 => form.close = !form.close,
            KeyCode::Left | KeyCode::Right if form.focus == 5 => form.close = !form.close,
            KeyCode::Enter if form.focus == CONTACT_LINK => {
                let raw = form.fields[CONTACT_LINK].input.value.trim().to_string();
                if raw.is_empty() {
                    form.focus = 1;
                } else {
                    match describe_account(&raw) {
                        Ok((account, _)) => {
                            form.accounts.push(account);
                            form.fields[CONTACT_LINK].input.clear();
                            form.detected = None;
                            if form.fields[1].input.is_empty() {
                                form.focus = 1;
                            }
                        }
                        Err(e) => form.error = Some(e),
                    }
                }
            }
            KeyCode::Enter
                if form.focus == CONTACT_SUBMIT_ROW
                    || key.modifiers.contains(KeyModifiers::CONTROL) =>
            {
                let raw = form.fields[CONTACT_LINK].input.value.trim().to_string();
                if !raw.is_empty() {
                    match describe_account(&raw) {
                        Ok((account, _)) => form.accounts.push(account),
                        Err(e) => {
                            form.error = Some(e);
                            self.overlay = Some(Overlay::AddContact(form.clone()));
                            return vec![];
                        }
                    }
                }
                let name = form.fields[1].input.value.trim().to_string();
                let name = if name.is_empty() {
                    form.accounts
                        .first()
                        .and_then(|a| a["handle"].as_str().or(a["label"].as_str()))
                        .unwrap_or("")
                        .to_string()
                } else {
                    name
                };
                if name.is_empty() {
                    form.error = Some("Add a name or a link".into());
                    self.overlay = Some(Overlay::AddContact(form.clone()));
                    return vec![];
                }
                let cities = form.fields[3]
                    .input
                    .value
                    .split(';')
                    .map(|c| c.trim().to_string())
                    .filter(|c| !c.is_empty())
                    .collect();
                let contact = NewContact {
                    name,
                    accounts: form.accounts.clone(),
                    met: Some(form.fields[2].input.value.clone()),
                    home_cities: cities,
                    phone: Some(form.fields[4].input.value.clone()),
                    close: form.close,
                };
                self.status("Saving contact…");
                return vec![self.job(Job::SaveContact(contact))];
            }
            KeyCode::Enter => form.focus = (form.focus + 1) % rows,
            _ if form.focus < 5 => {
                form.fields[form.focus].input.key(key, false);
            }
            _ => {}
        }
        self.overlay = Some(Overlay::AddContact(form.clone()));
        vec![]
    }

    fn compose_key(&mut self, c: &mut ComposeState, key: KeyEvent) -> Vec<Effect> {
        c.error = None;
        match key.code {
            KeyCode::Esc => return vec![],
            KeyCode::Tab => c.focus = (c.focus + 1) % 4,
            KeyCode::BackTab => c.focus = (c.focus + 3) % 4,
            KeyCode::Left if c.focus == 1 => c.audience = (c.audience + 2) % 3,
            KeyCode::Right | KeyCode::Char(' ') if c.focus == 1 => {
                c.audience = (c.audience + 1) % 3
            }
            KeyCode::Enter
                if c.focus == 0
                    && key
                        .modifiers
                        .intersects(KeyModifiers::ALT | KeyModifiers::SHIFT) =>
            {
                c.text.insert("\n");
            }
            KeyCode::Enter
                if c.focus == 3
                    || c.focus == 0
                    || key.modifiers.contains(KeyModifiers::CONTROL) =>
            {
                if c.text.is_empty() {
                    c.error = Some("Write something first".into());
                    return vec![];
                }
                let location = match resolve_location(c.location.value.trim()) {
                    Ok(l) => l,
                    Err(e) => {
                        c.error = Some(e);
                        return vec![];
                    }
                };
                let job = Job::Publish {
                    text: c.text.value.clone(),
                    audience: AUDIENCES[c.audience].0.into(),
                    parent: None,
                    location,
                };
                self.status("Posting…");
                return vec![self.job(job)];
            }
            KeyCode::Enter => c.focus = (c.focus + 1) % 4,
            _ => match c.focus {
                0 => {
                    c.text.key(key, true);
                }
                2 => {
                    c.location.key(key, false);
                }
                _ => {}
            },
        }
        vec![]
    }

    fn auth_key(&mut self, key: KeyEvent) -> Vec<Effect> {
        if self.auth.busy {
            return vec![];
        }
        let fields = self.auth.fields.len();
        let rows = fields + 2;
        match key.code {
            KeyCode::Esc if self.auth.focus > 0 => self.auth.focus = 0,
            KeyCode::Esc => return vec![Effect::Quit],
            KeyCode::Tab | KeyCode::Down => self.auth.focus = (self.auth.focus + 1) % rows,
            KeyCode::BackTab | KeyCode::Up => self.auth.focus = (self.auth.focus + rows - 1) % rows,
            KeyCode::Left | KeyCode::Right if self.auth.focus == 0 => {
                let modes = self.auth.modes.clone();
                let i = modes.iter().position(|m| *m == self.auth.mode).unwrap_or(0);
                let next = if key.code == KeyCode::Right {
                    (i + 1) % modes.len()
                } else {
                    (i + modes.len() - 1) % modes.len()
                };
                self.auth.pairing = None;
                self.auth.pair_approved = false;
                self.set_auth_mode(modes[next]);
                self.auth.focus = 0;
            }
            KeyCode::Enter if self.auth.focus == fields + 1 || self.auth.focus == fields => {
                return self.submit_auth()
            }
            KeyCode::Enter => self.auth.focus = (self.auth.focus + 1) % rows,
            _ if self.auth.focus >= 1 && self.auth.focus <= fields => {
                self.auth.fields[self.auth.focus - 1].input.key(key, false);
            }
            KeyCode::Char('q') => return vec![Effect::Quit],
            _ => {}
        }
        vec![]
    }

    fn field(&self, label: &str) -> String {
        self.auth
            .fields
            .iter()
            .find(|f| f.label == label)
            .map(|f| f.input.value.trim().to_string())
            .unwrap_or_default()
    }
    fn secret_field(&self, label: &str) -> String {
        self.auth
            .fields
            .iter()
            .find(|f| f.label == label)
            .map(|f| f.input.value.clone())
            .unwrap_or_default()
    }

    fn submit_auth(&mut self) -> Vec<Effect> {
        let job = match self.auth.mode {
            AuthMode::Unlock => Job::Unlock {
                password: self.secret_field("Password"),
            },
            AuthMode::Login | AuthMode::Signup if self.field("Email").is_empty() => {
                self.error("Enter your email");
                return vec![];
            }
            AuthMode::Login | AuthMode::Signup if self.auth.verification_id.is_none() => {
                self.api_url = self.field("Server");
                Job::EmailCode {
                    api_url: self.field("Server"),
                    email: self.field("Email"),
                }
            }
            AuthMode::Login => Job::Login {
                api_url: self.field("Server"),
                email: self.field("Email"),
                password: self.secret_field("Password"),
                verification_id: self.auth.verification_id.clone().unwrap_or_default(),
                code: self.field("Email code"),
            },
            AuthMode::Signup => {
                if self.secret_field("Password") != self.secret_field("Confirm password") {
                    self.error("Passwords differ");
                    return vec![];
                }
                Job::Signup {
                    api_url: self.field("Server"),
                    email: self.field("Email"),
                    username: self.field("Username"),
                    password: self.secret_field("Password"),
                    verification_id: self.auth.verification_id.clone().unwrap_or_default(),
                    code: self.field("Email code"),
                }
            }
            AuthMode::Pair if self.auth.pair_approved => {
                if self.secret_field("New local password") != self.secret_field("Confirm password")
                {
                    self.error("Passwords differ");
                    return vec![];
                }
                Job::PairFinish {
                    password: self.secret_field("New local password"),
                }
            }
            AuthMode::Pair => {
                self.api_url = self.field("Server");
                Job::PairStart {
                    api_url: self.field("Server"),
                }
            }
        };
        self.auth.busy = true;
        self.status = None;
        vec![self.job(job)]
    }
}

fn new_contact_form() -> ContactFormState {
    ContactFormState {
        fields: vec![
            Field {
                hint: Some("Paste a link or type platform:handle, e.g. signal:+49151…".into()),
                ..Field::text("Link or handle", "")
            },
            Field::text("Name", ""),
            Field {
                hint: Some("A place name, e.g. xHain Hack & Makespace".into()),
                ..Field::text("Where you met", "")
            },
            Field {
                hint: Some("Separate several with ;".into()),
                ..Field::text("Home cities", "")
            },
            Field::text("Phone", ""),
        ],
        focus: 0,
        accounts: vec![],
        close: false,
        detected: None,
        error: None,
    }
}

/// Recognise a pasted link/handle with the core parser (`platform:value` for typed handles).
pub fn describe_account(raw: &str) -> Result<(Value, String), String> {
    let parsed = match raw.split_once(':') {
        Some((platform, value))
            if !value.starts_with("//")
                && ["signal", "whatsapp", "telegram", "instagram"]
                    .contains(&platform.to_lowercase().as_str()) =>
        {
            links::typed_account(&platform.to_lowercase(), value)?
        }
        _ => links::parse_contact_link(raw)
            .ok_or_else(|| "Not a link or handle SocialHub recognises".to_string())?,
    };
    let mut account = Value::Object(links::sanitize_account(&parsed).ok_or("invalid_account")?);
    account["via"] = serde_json::json!("paste");
    let platform = account["platform"].as_str().unwrap_or("link").to_string();
    let label = account["label"].as_str().unwrap_or("").to_string();
    let mut text = format!("{} · {label}", platform_name(&platform));
    if let Some(note) = account["note"].as_str() {
        text.push_str(&format!(" ({note})"));
    }
    Ok((account, text))
}

pub fn platform_name(platform: &str) -> &str {
    match platform {
        "signal" => "Signal",
        "whatsapp" => "WhatsApp",
        "telegram" => "Telegram",
        "instagram" => "Instagram",
        "socialhub" => "SocialHub",
        "link" => "Link",
        "text" => "Note",
        other => other,
    }
}

/// "Berlin" → city centre; "Label @ 52.5,13.4" → exact spot; "" → no location.
pub fn resolve_location(text: &str) -> Result<Option<Value>, String> {
    if text.is_empty() {
        return Ok(None);
    }
    let (precision, label, lat, lon) = if let Some((label, coords)) = text.split_once('@') {
        let (lat, lon) = coords
            .split_once(',')
            .ok_or("Use Label @ latitude,longitude")?;
        let lat: f64 = lat.trim().parse().map_err(|_| "Invalid latitude")?;
        let lon: f64 = lon.trim().parse().map_err(|_| "Invalid longitude")?;
        ("exact", label.trim().to_string(), lat, lon)
    } else {
        let p = grouping::known_city(text)
            .ok_or("Unknown city. Use a known city, or Label @ latitude,longitude")?;
        ("city", text.to_string(), p.latitude, p.longitude)
    };
    socialhub_client_core::timeline::location(
        precision,
        &label,
        (lat * 1e6).round() as i64,
        (lon * 1e6).round() as i64,
    )
    .map(Some)
    .map_err(|e| e.to_string())
}

/// Map group indices from a filtered slice back to the full item list.
fn remap(mut groups: Vec<Group>, keep: &[usize]) -> Vec<Group> {
    for g in &mut groups {
        for i in &mut g.items {
            *i = keep[*i];
        }
    }
    groups
}

/// Move one grid row up/down across groups of `sizes` laid out in `cols` columns.
pub fn grid_move(sizes: &[usize], flat: usize, cols: usize, down: bool) -> usize {
    let total: usize = sizes.iter().sum();
    if total == 0 {
        return 0;
    }
    let (mut g, mut i, mut start) = (0, flat, 0);
    while g < sizes.len() && i >= sizes[g] {
        i -= sizes[g];
        start += sizes[g];
        g += 1;
    }
    if g >= sizes.len() {
        return total - 1;
    }
    let col = i % cols;
    if down {
        if i + cols < sizes[g] {
            return start + i + cols;
        }
        let last_row_start = (sizes[g] - 1) / cols * cols;
        if i < last_row_start {
            return start + sizes[g] - 1;
        }
        let mut ng = g + 1;
        while ng < sizes.len() && sizes[ng] == 0 {
            ng += 1;
        }
        if ng >= sizes.len() {
            return flat;
        }
        let next_start: usize = sizes[..ng].iter().sum();
        next_start + col.min(sizes[ng] - 1)
    } else {
        if i >= cols {
            return start + i - cols;
        }
        let mut pg = g;
        loop {
            if pg == 0 {
                return flat;
            }
            pg -= 1;
            if sizes[pg] > 0 {
                break;
            }
        }
        let prev_start: usize = sizes[..pg].iter().sum();
        let last_row = (sizes[pg] - 1) / cols * cols;
        prev_start + (last_row + col).min(sizes[pg] - 1)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn grid_moves_between_groups() {
        // Groups of 5 and 2 in 3 columns:  [0 1 2 / 3 4] [5 6]
        assert_eq!(grid_move(&[5, 2], 1, 3, true), 4);
        assert_eq!(grid_move(&[5, 2], 2, 3, true), 4);
        assert_eq!(grid_move(&[5, 2], 4, 3, true), 6);
        assert_eq!(grid_move(&[5, 2], 6, 3, false), 4);
        assert_eq!(grid_move(&[5, 2], 5, 3, false), 3);
        assert_eq!(grid_move(&[5, 2], 0, 3, false), 0);
    }
    #[test]
    fn locations_resolve() {
        let l = resolve_location("Berlin").unwrap().unwrap();
        assert_eq!(l["precision"], "city");
        assert_eq!(l["lat_e6"], 52_520_000);
        let e = resolve_location("xHain @ 52.5126,13.4208")
            .unwrap()
            .unwrap();
        assert_eq!(e["precision"], "exact");
        assert!(resolve_location("Atlantis").is_err());
        assert_eq!(resolve_location("").unwrap(), None);
    }
}
