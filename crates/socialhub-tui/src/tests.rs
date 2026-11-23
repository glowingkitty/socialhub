//! Screen tests: drive `Ui` with key events against the demo backend and check the rendered
//! terminal text (ratatui `TestBackend`), across terminal sizes.
use crate::{
    app::{Detail, Effect, Focus, Overlay, Section, Ui},
    demo::Demo,
    theme::{ColorMode, PaletteName, Theme},
    view,
    worker::Job,
};
use crossterm::event::{KeyCode, KeyEvent, KeyModifiers};
use ratatui::{backend::TestBackend, Terminal};

const NOW: i64 = 1_792_756_800; // Fri 2026-10-23 12:00 UTC, the web demo's "today"

struct Harness {
    ui: Ui,
    demo: Demo,
    jobs: Vec<String>,
}

impl Harness {
    fn new() -> Self {
        let theme = Theme::new(PaletteName::Terracotta, false, ColorMode::TrueColor);
        let mut ui = Ui::new(theme, "http://localhost:8017", "Berlin");
        ui.now = NOW;
        let mut h = Self {
            ui,
            demo: Demo::new(NOW),
            jobs: vec![],
        };
        h.run(vec![Effect::Job(Job::Init)]);
        h
    }
    fn signed_in() -> Self {
        let mut h = Self::new();
        h.type_text("alex@example.org");
        h.key(KeyCode::Enter); // a new device first gets an email code
        assert!(h.ui.auth.verification_id.is_some(), "code sent");
        assert_eq!(h.ui.auth.fields[2].label, "Email code");
        h.type_text("123456");
        h.key(KeyCode::Tab);
        h.type_text("correct horse battery staple");
        h.key(KeyCode::Enter);
        assert!(h.ui.signed_in, "demo login signs in");
        h
    }
    fn run(&mut self, mut effects: Vec<Effect>) {
        while !effects.is_empty() {
            for e in std::mem::take(&mut effects) {
                if let Effect::Job(job) = e {
                    self.jobs.push(job.name().to_string());
                    for r in self.demo.handle(job) {
                        effects.extend(self.ui.apply(r));
                    }
                }
            }
        }
    }
    fn key_mod(&mut self, code: KeyCode, m: KeyModifiers) {
        let fx = self.ui.key(KeyEvent::new(code, m));
        self.run(fx);
    }
    fn key(&mut self, code: KeyCode) {
        self.key_mod(code, KeyModifiers::NONE);
    }
    fn type_text(&mut self, s: &str) {
        for c in s.chars() {
            self.key(KeyCode::Char(c));
        }
    }
    fn render(&mut self, w: u16, h: u16) -> String {
        let mut t = Terminal::new(TestBackend::new(w, h)).unwrap();
        t.draw(|f| view::draw(&mut self.ui, f)).unwrap();
        let buf = t.backend().buffer().clone();
        let mut out = String::new();
        for y in 0..h {
            for x in 0..w {
                out.push_str(buf[(x, y)].symbol());
            }
            out.push('\n');
        }
        out
    }
}

#[test]
fn login_screen_then_people_grouped_like_the_web() {
    let mut h = Harness::new();
    let screen = h.render(100, 30);
    assert!(screen.contains("SocialHub"));
    assert!(screen.contains("Log in"));
    assert!(screen.contains("Pair this device"));
    let mut h = Harness::signed_in();
    let screen = h.render(120, 40);
    for text in [
        "Close friends nearby",
        "Berlin",
        "People you've met nearby",
        "Marco",
        "People",
        "Posts",
        "Events",
        "Spaces",
        "Chats",
    ] {
        assert!(screen.contains(text), "missing {text}\n{screen}");
    }
    // Close friends come before people you've met; Potsdam (27 km) before Leipzig.
    let close = screen.find("Close friends nearby").unwrap();
    let met = screen.find("People you've met nearby").unwrap();
    assert!(close < met);
    let groups: Vec<_> = h.ui.groups[0]
        .iter()
        .map(|g| {
            (
                g.kicker.clone().unwrap_or_default(),
                g.title.clone().unwrap_or_default(),
            )
        })
        .collect();
    let potsdam = groups.iter().position(|g| g.1 == "Potsdam").unwrap();
    let leipzig = groups.iter().position(|g| g.1 == "Leipzig").unwrap();
    assert!(potsdam < leipzig);
}

#[test]
fn number_keys_and_tab_switch_sections() {
    let mut h = Harness::signed_in();
    h.key(KeyCode::Char('2'));
    assert_eq!(h.ui.section, Section::Posts);
    let s = h.render(110, 40);
    assert!(
        s.contains("Your posts") || s.contains("Posts from close friends nearby"),
        "{s}"
    );
    assert!(s.contains("⌖ xHain Hack & Makespace"));
    h.key(KeyCode::Tab);
    assert_eq!(h.ui.section, Section::Events);
    let s = h.render(110, 40);
    assert!(s.contains("Events nearby"));
    assert!(s.contains("Christopher and 1 more are going"));
    h.key(KeyCode::Char('5'));
    let s = h.render(110, 40);
    assert!(s.contains("Recent chats from the past week"));
    assert!(s.contains("Chats from the last month"));
    h.key(KeyCode::BackTab);
    assert_eq!(h.ui.section, Section::Spaces);
}

#[test]
fn profile_shows_web_actions_and_toggles_close() {
    let mut h = Harness::signed_in();
    h.key(KeyCode::Enter);
    let Some(Detail::Person(key)) = h.ui.detail.clone() else {
        panic!("profile opens")
    };
    let s = h.render(130, 40);
    assert!(s.contains("Message (m)"), "{s}");
    assert!(s.contains("Follow (f)"));
    assert!(s.contains("Close ▾"));
    h.key(KeyCode::Char('c'));
    let p = h.ui.people.iter().find(|p| p.key == key).unwrap();
    assert_eq!(p.relation, crate::model::Relation::Met);
    assert!(h.jobs.contains(&"SetRelation".to_string()));
}

#[test]
fn add_contact_detects_platform_and_saves() {
    let mut h = Harness::signed_in();
    h.key(KeyCode::Char('a'));
    assert!(matches!(h.ui.overlay, Some(Overlay::AddContact(_))));
    let fx = h.ui.paste("https://wa.me/4915112345678");
    h.run(fx);
    let s = h.render(110, 36);
    assert!(s.contains("✓ WhatsApp"), "{s}");
    h.key(KeyCode::Enter); // adds the account and moves on to the name
    let Some(Overlay::AddContact(form)) = &h.ui.overlay else {
        panic!("form stays open")
    };
    assert_eq!(form.accounts.len(), 1);
    h.type_text("Nina Weber");
    h.key(KeyCode::Tab);
    h.type_text("Tempelhofer Feld");
    h.key(KeyCode::Tab);
    h.type_text("Berlin");
    h.key_mod(KeyCode::Enter, KeyModifiers::CONTROL);
    assert!(h.ui.overlay.is_none());
    assert!(h
        .ui
        .people
        .iter()
        .any(|p| p.name == "Nina Weber" && p.city.as_deref() == Some("Berlin")));
}

#[test]
fn posts_open_with_comments_and_comment_can_be_sent() {
    let mut h = Harness::signed_in();
    h.key(KeyCode::Char('2'));
    let pos =
        h.ui.order(Section::Posts)
            .iter()
            .position(|&i| h.ui.posts[i].id == "p2")
            .unwrap();
    h.ui.selected[1] = pos;
    h.key(KeyCode::Enter);
    let s = h.render(120, 40);
    assert!(s.contains("Count me in for Friday!"), "{s}");
    h.key(KeyCode::Char('c'));
    assert_eq!(h.ui.focus, Focus::Composer);
    h.type_text("See you there");
    h.key(KeyCode::Enter);
    let p = h.ui.posts.iter().find(|p| p.id == "p2").unwrap();
    assert!(p.comments.iter().any(|c| c.text == "See you there"));
}

#[test]
fn new_post_with_city_location() {
    let mut h = Harness::signed_in();
    h.key(KeyCode::Char('2'));
    h.key(KeyCode::Char('n'));
    h.type_text("Bread is out of the oven");
    h.key(KeyCode::Enter);
    assert!(h.ui.overlay.is_none());
    let p = &h.ui.posts[0];
    assert_eq!(p.text, "Bread is out of the oven");
    assert_eq!(p.location.as_deref(), Some("Berlin"));
}

#[test]
fn chat_opens_and_sends() {
    let mut h = Harness::signed_in();
    h.key(KeyCode::Char('5'));
    h.key(KeyCode::Enter);
    assert_eq!(h.ui.focus, Focus::Composer);
    h.type_text("On my way!");
    h.key(KeyCode::Enter);
    let s = h.render(120, 36);
    assert!(s.contains("On my way!"), "{s}");
    assert!(s.contains("End-to-end encrypted"));
}

#[test]
fn search_filters_the_list() {
    let mut h = Harness::signed_in();
    h.key(KeyCode::Char('/'));
    h.type_text("len");
    let names: Vec<_> =
        h.ui.order(Section::People)
            .iter()
            .map(|&i| h.ui.people[i].name.clone())
            .collect();
    assert_eq!(names, ["Lena"]);
    h.key(KeyCode::Enter);
    h.key(KeyCode::Esc);
    assert_eq!(h.ui.order(Section::People).len(), h.ui.people.len());
}

#[test]
fn debug_panel_and_help() {
    let mut h = Harness::signed_in();
    h.key(KeyCode::Char('D'));
    let s = h.render(140, 40);
    assert!(s.contains("Debug"));
    assert!(s.contains("Slowest routes"));
    assert!(s.contains("Requests"));
    h.key(KeyCode::Char('?'));
    let s = h.render(140, 40);
    assert!(s.contains("Debug panel"));
}

#[test]
fn every_screen_renders_at_every_size() {
    let mut h = Harness::signed_in();
    for section in ['1', '2', '3', '4', '5'] {
        h.key(KeyCode::Char(section));
        for open in [false, true] {
            if open {
                h.key(KeyCode::Enter);
                h.key(KeyCode::Esc);
                h.key(KeyCode::Enter);
            }
            for (w, ht) in [
                (20, 8),
                (40, 14),
                (60, 20),
                (80, 24),
                (100, 30),
                (160, 50),
                (240, 70),
            ] {
                h.render(w, ht);
            }
            h.key(KeyCode::Esc);
            h.key(KeyCode::Esc);
        }
    }
    for p in PaletteName::ALL {
        for dark in [false, true] {
            for mode in [ColorMode::TrueColor, ColorMode::Indexed, ColorMode::None] {
                h.ui.theme = Theme::new(p, dark, mode);
                h.render(100, 30);
            }
        }
    }
}

#[test]
fn feed_paging_requests_more_near_the_end() {
    let mut h = Harness::signed_in();
    h.key(KeyCode::Char('2'));
    h.ui.feed_more = true;
    h.ui.loading.insert("Posts", false);
    let before = h.jobs.iter().filter(|j| *j == "Feed").count();
    h.key(KeyCode::Char('G'));
    let after = h.jobs.iter().filter(|j| *j == "Feed").count();
    assert_eq!(
        after,
        before + 1,
        "scrolling to the end loads the next page"
    );
}

#[test]
fn signup_and_pairing_flows() {
    let mut h = Harness::new();
    h.key(KeyCode::Up); // to the mode row
    while h.ui.auth.focus != 0 {
        h.key(KeyCode::Up);
    }
    h.key(KeyCode::Right);
    assert_eq!(h.ui.auth.mode, crate::app::AuthMode::Signup);
    h.key(KeyCode::Tab);
    h.key(KeyCode::Tab);
    h.type_text("new@example.org");
    h.key(KeyCode::Enter);
    h.key(KeyCode::Enter);
    assert!(h.ui.auth.verification_id.is_some());
    assert_eq!(h.ui.auth.fields.len(), 6);
    let s = h.render(100, 40);
    assert!(s.contains("Email code"));
    // Pairing shows the link, code and a QR code.
    let mut h = Harness::new();
    while h.ui.auth.focus != 0 {
        h.key(KeyCode::Up);
    }
    h.key(KeyCode::Left);
    assert_eq!(h.ui.auth.mode, crate::app::AuthMode::Pair);
    h.key(KeyCode::Tab);
    h.key(KeyCode::Tab);
    h.key(KeyCode::Enter);
    let s = h.render(100, 60);
    assert!(s.contains("3f9a1c2b7d10"), "{s}");
    assert!(s.contains('█') || s.contains('▀'));
}
