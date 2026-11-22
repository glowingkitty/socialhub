//! Offline demo backend (`socialhub-tui --demo`): answers jobs from fixtures shaped like the web
//! demo, so the UI can be explored and tested without a server. Never used with real data.
use crate::{
    model::{Chat, Comment, Event, Message, Person, Post, Relation, Space},
    worker::{Auth, Job, NetStats, Reply, Timing},
};
use socialhub_client_core::grouping::{known_city, Point};

pub struct Demo {
    now: i64,
    people: Vec<Person>,
    posts: Vec<Post>,
    events: Vec<Event>,
    spaces: Vec<Space>,
    chats: Vec<Chat>,
    page: usize,
}

const ME: &str = "alex";

fn person(
    name: &str,
    user: Option<&str>,
    relation: Relation,
    city: &str,
    met: Option<&str>,
) -> Person {
    let key = name.to_lowercase().replace(' ', "-");
    Person {
        key: format!("demo:{key}"),
        name: name.into(),
        username: user.map(String::from),
        contact_id: Some(format!("c-{key}")),
        account_id: user.map(|u| format!("acct-{u}")),
        relation,
        city: Some(city.into()),
        point: known_city(city),
        home_cities: vec![city.into()],
        met_at: met.map(String::from),
        met_date: met.map(|_| "2026-09-12".into()),
        phone: None,
        email: None,
        notes: None,
        accounts: vec![],
        preferred: None,
        following: false,
        pending_request: false,
        sync: Some("synced".into()),
    }
}

#[allow(clippy::too_many_arguments)]
fn post(
    id: &str,
    author: &str,
    text: &str,
    ago_min: i64,
    now: i64,
    audience: &str,
    place: Option<(&str, f64, f64)>,
    likes: u32,
) -> Post {
    Post {
        id: id.into(),
        author: author.into(),
        author_id: format!("acct-{}", author.to_lowercase()),
        text: text.into(),
        created_at: Some(now - ago_min * 60),
        audience: audience.into(),
        readable: true,
        error: None,
        location: place.map(|p| p.0.to_string()),
        point: place.map(|(_, latitude, longitude)| Point {
            latitude,
            longitude,
        }),
        likes,
        liked: false,
        comments: vec![],
        comments_loaded: false,
    }
}

impl Demo {
    pub fn new(now: i64) -> Self {
        let people = vec![
            person(
                "Marco",
                Some("marco"),
                Relation::Close,
                "Berlin",
                Some("xHain Hack & Makespace"),
            ),
            person(
                "Jakob",
                Some("jakob"),
                Relation::Close,
                "Berlin",
                Some("Sunday Drawing Circle"),
            ),
            person(
                "Matteo",
                None,
                Relation::Close,
                "Berlin",
                Some("Neighbourhood Garden"),
            ),
            person(
                "Karim",
                Some("karim"),
                Relation::Met,
                "Berlin",
                Some("A Table for Everyone"),
            ),
            person("Ada", None, Relation::Met, "Berlin", None),
            person(
                "Lena",
                Some("lena"),
                Relation::Met,
                "Berlin",
                Some("Neighbourhood Garden"),
            ),
            person(
                "Amina",
                Some("amina"),
                Relation::Met,
                "Berlin",
                Some("Neighbourhood Garden"),
            ),
            person(
                "Christopher",
                Some("christopher"),
                Relation::Met,
                "Potsdam",
                Some("xHain Hack & Makespace"),
            ),
            person("Sofia", None, Relation::Met, "Leipzig", Some("Spinnerei")),
            person("spokeandsteel.cc", None, Relation::Met, "Hamburg", None),
        ];
        let x = ("xHain Hack & Makespace", 52.5126, 13.4208);
        let garden = ("Neighbourhood Garden", 52.4874, 13.4251);
        let posts = vec![
            post("p1", "Alex", "A small thank you to everyone who made space at the workbench this week. I'm looking forward to the next shared afternoon.", 3 * 24 * 60, now, "met", Some(x), 3),
            post("p2", "Marco", "A table full of half-finished ideas and really good company. Thanks to everyone who came to crafting night at xHain! Who's joining us again on Friday?", 2, now, "met", Some(x), 12),
            post("p3", "Amina", "We have two spots left for Saturday's community garden afternoon. No green thumb required. Bring yourself; we'll bring the tea and the spare gloves. 🌱", 60, now, "public", Some(garden), 8),
            post("p4", "Christopher", "Potsdam sunset from the Brauhausberg. Worth the climb.", 26 * 60, now, "close", Some(("Potsdam", 52.3906, 13.0645)), 5),
            post("p5", "Lena", "Such a lovely afternoon. Let's do it again soon!", 5 * 60, now, "met", None, 2),
        ];
        let at = |days: i64, h: i64| (now - now.rem_euclid(86_400)) + days * 86_400 + h * 3600;
        let event = |id: &str,
                     title: &str,
                     venue: &str,
                     d: i64,
                     h: i64,
                     len: i64,
                     going: &[&str],
                     desc: &str| Event {
            id: id.into(),
            title: title.into(),
            description: desc.into(),
            venue: Some(venue.into()),
            city: Some("Berlin".into()),
            point: None,
            starts_at: Some(at(d, h)),
            ends_at: Some(at(d, h + len)),
            url: None,
            going: going.iter().map(|s| s.to_string()).collect(),
            joined: false,
        };
        let events = vec![
            event(
                "e1",
                "Neurodivergent Crafting Night",
                "xHain Hack & Makespace",
                0,
                18,
                3,
                &["Christopher", "Marco"],
                "Bring a project or start one. Quiet corner, snacks, no pressure.",
            ),
            event(
                "e2",
                "An Afternoon in the Garden",
                "Neighbourhood Garden",
                1,
                14,
                3,
                &["Amina"],
                "Planting, weeding, tea. Gloves provided.",
            ),
            event(
                "e3",
                "Sunday Drawing Circle",
                "Café Fincan",
                2,
                15,
                2,
                &[],
                "Bring paper; we bring pencils.",
            ),
            event(
                "e4",
                "A Table for Everyone",
                "Kiezküche",
                6,
                19,
                3,
                &["Karim"],
                "Cook together, eat together.",
            ),
        ];
        let space =
            |id: &str, title: &str, cat: &str, city: &str, addr: &str, hours: &str, desc: &str| {
                Space {
                    id: id.into(),
                    title: title.into(),
                    category: cat.into(),
                    description: desc.into(),
                    address: Some(addr.into()),
                    hours: Some(hours.into()),
                    city: Some(city.into()),
                    point: None,
                    saved: false,
                    saves: 4,
                }
            };
        let spaces = vec![
            space(
                "s1",
                "xHain Hack & Makespace",
                "Makerspace",
                "Berlin",
                "Grünberger Str. 14, 10243 Berlin",
                "Tue–Sun 14:00–22:00",
                "Open workshop with electronics, sewing and a laser cutter.",
            ),
            space(
                "s2",
                "Neighbourhood Garden",
                "Community garden",
                "Berlin",
                "Hasenheide 54, 10967 Berlin",
                "Daily 9:00–19:00",
                "Shared beds and a tool shed.",
            ),
            space(
                "s3",
                "Spinnerei",
                "Arts centre",
                "Leipzig",
                "Spinnereistraße 7, 04179 Leipzig",
                "Tue–Sat 11:00–18:00",
                "Galleries and studios in a former cotton mill.",
            ),
        ];
        let msg = |id: &str, author: &str, text: &str, ago: i64| Message {
            id: id.into(),
            author: author.into(),
            mine: author == ME,
            text: text.into(),
            created_at: Some(now - ago * 60),
        };
        let chats = vec![
            Chat {
                id: "c1".into(),
                title: "christopher".into(),
                members: vec!["christopher".into()],
                unread: 2,
                last_at: Some(now - 90),
                messages: vec![
                    msg("m1", ME, "Are you coming tonight?", 30),
                    msg(
                        "m2",
                        "christopher",
                        "Perfect. I'll save you a seat. See you at xHain around 6?",
                        2,
                    ),
                ],
            },
            Chat {
                id: "c2".into(),
                title: "lena".into(),
                members: vec!["lena".into()],
                unread: 0,
                last_at: Some(now - 26 * 3600),
                messages: vec![msg(
                    "m3",
                    "lena",
                    "Such a lovely afternoon. Let's do it again soon!",
                    26 * 60,
                )],
            },
            Chat {
                id: "c3".into(),
                title: "Friday Makers".into(),
                members: vec!["marco".into(), "jakob".into()],
                unread: 3,
                last_at: Some(now - 3 * 3600),
                messages: vec![msg("m4", "marco", "I'm on cake duty 🍰", 180)],
            },
            Chat {
                id: "c4".into(),
                title: "sofia".into(),
                members: vec!["sofia".into()],
                unread: 0,
                last_at: Some(now - 14 * 86_400),
                messages: vec![msg(
                    "m5",
                    "sofia",
                    "Next time you're in Leipzig, the Spinnerei tour!",
                    14 * 1440,
                )],
            },
        ];
        Self {
            now,
            people,
            posts,
            events,
            spaces,
            chats,
            page: 0,
        }
    }

    fn timing(label: &str, items: usize) -> Reply {
        Reply::Timing(Timing {
            label: label.into(),
            total_ms: 1.0,
            net: NetStats::default(),
            decrypt_ms: None,
            items,
            unreadable: 0,
        })
    }

    pub fn handle(&mut self, job: Job) -> Vec<Reply> {
        let label = job.name();
        let mut out = match job {
            Job::Init => vec![Reply::Auth(Auth::SignedOut)],
            Job::Login { .. }
            | Job::Unlock { .. }
            | Job::Signup { .. }
            | Job::PairFinish { .. } => {
                vec![Reply::SignedIn {
                    username: ME.into(),
                    account_id: "acct-alex".into(),
                }]
            }
            Job::EmailCode { .. } => vec![Reply::CodeSent {
                verification_id: "demo".into(),
                delivery: "development_mailbox".into(),
            }],
            Job::PairStart { .. } => vec![Reply::Pairing {
                url: "https://example.org/#purpose=device-pair&pair_id=demo".into(),
                code: "3f9a1c2b7d10".into(),
            }],
            Job::PairPoll => vec![Reply::PairApproved],
            Job::People { .. } => vec![Reply::People(self.people.clone())],
            Job::Feed { reset } => {
                if reset {
                    self.page = 0;
                }
                self.page += 1;
                let posts = if self.page == 1 {
                    self.posts.clone()
                } else {
                    vec![]
                };
                vec![Reply::Feed {
                    posts,
                    append: !reset,
                    more: false,
                }]
            }
            Job::Comments { post_id } => vec![Reply::Comments {
                comments: if post_id == "p2" {
                    vec![Comment {
                        id: "r1".into(),
                        author: "Jakob".into(),
                        author_id: "acct-jakob".into(),
                        text: "Count me in for Friday!".into(),
                        created_at: Some(self.now - 60),
                    }]
                } else {
                    vec![]
                },
                post_id,
            }],
            Job::Publish {
                text,
                parent,
                location,
                audience,
            } => match parent {
                Some(p) => {
                    let post = self.posts.iter_mut().find(|x| x.id == p);
                    let comments = post.map(|x| {
                        x.comments.push(Comment {
                            id: format!("r{}", x.comments.len() + 2),
                            author: "Alex".into(),
                            author_id: "acct-alex".into(),
                            text,
                            created_at: Some(self.now),
                        });
                        x.comments.clone()
                    });
                    vec![Reply::Comments {
                        post_id: p,
                        comments: comments.unwrap_or_default(),
                    }]
                }
                None => {
                    let place = location.as_ref().map(|l| {
                        (
                            l["label"].as_str().unwrap_or("").to_string(),
                            l["lat_e6"].as_i64().unwrap_or(0) as f64 / 1e6,
                            l["lon_e6"].as_i64().unwrap_or(0) as f64 / 1e6,
                        )
                    });
                    let mut p = post(
                        &format!("p{}", self.posts.len() + 1),
                        "Alex",
                        &text,
                        0,
                        self.now,
                        &audience,
                        None,
                        0,
                    );
                    if let Some((label, la, lo)) = place {
                        p.location = Some(label);
                        p.point = Some(Point {
                            latitude: la,
                            longitude: lo,
                        });
                    }
                    self.posts.insert(0, p);
                    vec![
                        Reply::Status("Posted".into()),
                        Reply::Feed {
                            posts: self.posts.clone(),
                            append: false,
                            more: false,
                        },
                    ]
                }
            },
            Job::SetRelation { person, close } => {
                if let Some(p) = self.people.iter_mut().find(|p| p.key == person.key) {
                    p.relation = if close {
                        Relation::Close
                    } else {
                        Relation::Met
                    };
                }
                vec![Reply::People(self.people.clone())]
            }
            Job::SaveContact(c) => {
                let mut p = person(
                    &c.name,
                    None,
                    if c.close {
                        Relation::Close
                    } else {
                        Relation::Met
                    },
                    c.home_cities.first().map(String::as_str).unwrap_or(""),
                    c.met.as_deref().filter(|m| !m.is_empty()),
                );
                if c.home_cities.is_empty() {
                    p.city = None;
                }
                self.people.push(p);
                vec![
                    Reply::Status("Contact saved".into()),
                    Reply::People(self.people.clone()),
                ]
            }
            Job::Events => vec![Reply::Events(self.events.clone())],
            Job::JoinEvent { event_id } => {
                if let Some(e) = self.events.iter_mut().find(|e| e.id == event_id) {
                    e.joined = true;
                }
                vec![Reply::Events(self.events.clone())]
            }
            Job::Spaces => vec![Reply::Spaces(self.spaces.clone())],
            Job::SaveSpace { space_id, save } => {
                if let Some(s) = self.spaces.iter_mut().find(|s| s.id == space_id) {
                    s.saved = save;
                }
                vec![Reply::Spaces(self.spaces.clone())]
            }
            Job::Chats => vec![Reply::Chats(self.chats.clone())],
            Job::OpenChat { chat_id } => self
                .chats
                .iter()
                .find(|c| c.id == chat_id)
                .map(|c| vec![Reply::Chat(c.clone())])
                .unwrap_or_default(),
            Job::SendChat { chat_id, text } => {
                let now = self.now;
                match self.chats.iter_mut().find(|c| c.id == chat_id) {
                    Some(c) => {
                        c.messages.push(Message {
                            id: format!("m{}", c.messages.len() + 10),
                            author: ME.into(),
                            mine: true,
                            text,
                            created_at: Some(now),
                        });
                        c.last_at = Some(now);
                        vec![Reply::Chat(c.clone())]
                    }
                    None => vec![],
                }
            }
            Job::NewChat { account_ids } => {
                let names: Vec<String> = account_ids
                    .iter()
                    .map(|a| a.trim_start_matches("acct-").to_string())
                    .collect();
                let chat = Chat {
                    id: format!("c{}", self.chats.len() + 1),
                    title: names.join(", "),
                    members: names,
                    unread: 0,
                    messages: vec![],
                    last_at: Some(self.now),
                };
                self.chats.push(chat.clone());
                vec![Reply::Chats(self.chats.clone()), Reply::Chat(chat)]
            }
            Job::Like { .. } | Job::Follow { .. } | Job::Meet { .. } => {
                vec![Reply::Status("Done (demo)".into())]
            }
            Job::Logout => vec![Reply::Auth(Auth::SignedOut)],
        };
        out.push(Self::timing(label, 0));
        out
    }
}
