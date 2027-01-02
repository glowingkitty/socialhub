use super::*;

fn settings() -> Settings {
    Settings {
        web_url: Some("https://app.example.org".into()),
        ..Settings::default()
    }
}
fn all(s: &Settings) -> Vec<(String, Email)> {
    let links = |kind| optional::Links::example(s, kind);
    let mut out = vec![];
    for lang in crate::i18n::languages() {
        for (name, email) in samples::people(s, lang, links) {
            out.push((format!("{lang}-{name}"), email));
        }
    }
    for (name, email) in samples::admin(s) {
        out.push((format!("en-{name}"), email));
    }
    out
}
/// The HTML without the embedded font, whose base64 could contain anything.
fn visible(html: &str) -> String {
    html.replace(fonts(), "")
}

#[test]
fn nothing_is_loaded_and_nobody_is_named() {
    let s = settings();
    for (name, email) in all(&s) {
        let html = email.html(&s);
        let seen = visible(&html);
        for bad in ["<img", "http://", "@import", "<link", "<script", "url("] {
            assert!(!seen.contains(bad), "{name}: {bad}");
        }
        // Every address is one of our own pages.
        for part in seen.split("https://").skip(1) {
            assert!(part.starts_with("app.example.org"), "{name}: {part:.40}");
        }
        let plain = email.plain(&s);
        for text in [&seen, &plain] {
            for private in ["Marco", "Bartsch", "Berlin", "openmates", "{"] {
                if private == "{" && std::ptr::eq(text, &seen) {
                    continue; // the style rules
                }
                assert!(!text.contains(private), "{name}: {private}\n{plain}");
            }
        }
        // A missing text would show its key.
        for key in plain.split("email.").skip(1) {
            assert!(!key.starts_with(char::is_alphabetic), "{name}: {plain}");
        }
        // Gmail cuts emails off at about 102 KB and drops styles over 16 KB from the first one
        // that crosses the line on: the dark colours come before the font.
        assert!(html.len() < 90_000, "{name}: {}", html.len());
        assert!(html.find("prefers-color-scheme") < html.find("@font-face"));
        assert!(style(&DARK).len() < 8_000);
    }
}

#[test]
fn the_code_copies_without_a_space() {
    let s = settings();
    for lang in crate::i18n::languages() {
        let email = code(lang, "SocialHub", Code::Signup, "482916");
        let html = visible(&email.html(&s));
        assert!(html.contains(">482<span style=\"padding-left:14px\">916</span>"));
        assert!(!html.contains("482 916"));
        assert!(html.contains("482916"), "the preheader has it in one piece");
        let plain = email.plain(&s);
        let first = plain.lines().next().unwrap();
        assert!(first.ends_with(": 482916"), "{first}");
    }
}

#[test]
fn only_optional_emails_can_be_turned_off() {
    let s = settings();
    for (name, email) in all(&s) {
        let optional = name.ends_with("connection-request") || name.ends_with("plan-ending");
        for text in [email.html(&s), email.plain(&s)] {
            assert_eq!(text.contains("/email/unsubscribe/"), optional, "{name}");
            assert_eq!(text.contains("/email/settings/"), optional, "{name}");
            assert!(text.contains("https://app.example.org/legal/imprint"));
            assert!(text.contains("https://app.example.org/legal/privacy"));
        }
    }
}

#[test]
fn text_from_people_is_escaped() {
    let s = settings();
    let email =
        crate::notices::decision_email("en", "A & B", "id", true, "<img src=x onerror=1>\"'");
    let html = visible(&email.html(&s));
    assert!(html.contains("&lt;img src=x onerror=1&gt;&quot;&#39;"));
    assert!(!html.contains("<img"));
    assert!(html.contains("A &amp; B"));
    assert!(email.plain(&s).contains("<img src=x onerror=1>"));
}

#[test]
fn the_name_and_logo_come_from_the_settings() {
    let s = Settings {
        product_name: "Zebra".into(),
        ..settings()
    };
    for (name, email) in all(&s) {
        let html = visible(&email.html(&s));
        assert!(
            html.contains(">Z</td>") && html.contains(">Zebra</td>"),
            "{name}"
        );
        assert!(!html.contains("SocialHub"), "{name}");
        assert!(!email.subject.contains("SocialHub"), "{name}");
    }
}

#[test]
fn brevo_gets_both_versions_and_the_product_as_sender() {
    let s = settings();
    let message = brevo_message(
        &s,
        "ari@example.org",
        "Subject",
        "plain",
        "<p>html</p>",
        &[("List-Unsubscribe-Post", "List-Unsubscribe=One-Click".into())],
    );
    assert_eq!(message["sender"]["name"], "SocialHub");
    assert_eq!(message["textContent"], "plain");
    assert_eq!(message["htmlContent"], "<p>html</p>");
    assert!(message["replyTo"].is_null());
    // Opens and clicks are counted without the address.
    assert_eq!(message["to"][0]["contactPixelTrackingConsent"], false);
    assert_eq!(
        message["headers"]["List-Unsubscribe-Post"],
        "List-Unsubscribe=One-Click"
    );
    let plain = brevo_message(&s, "ari@example.org", "S", "p", "h", &[]);
    assert!(plain["headers"].is_null());
}

#[test]
fn operator_commands_stand_apart() {
    let email = Email::operator(
        "SocialHub",
        "SocialHub: a post waits",
        "Post: 1\nWhy: x\n\nReview:\n  a queue\n  b decide\n",
    );
    assert_eq!(email.heading, "A post waits");
    assert!(matches!(&email.blocks[0], Block::Text(x) if x == "Post: 1\nWhy: x"));
    assert!(matches!(&email.blocks[1], Block::Text(x) if x == "Review:"));
    assert!(matches!(&email.blocks[2], Block::Commands(x) if x == "a queue\nb decide"));
}

fn luminance(hex: &str) -> f64 {
    let channel = |i: usize| {
        let v = f64::from(u8::from_str_radix(&hex[i..i + 2], 16).unwrap()) / 255.0;
        if v <= 0.03928 {
            v / 12.92
        } else {
            ((v + 0.055) / 1.055).powf(2.4)
        }
    };
    0.2126 * channel(1) + 0.7152 * channel(3) + 0.0722 * channel(5)
}

#[test]
fn colours_are_readable() {
    for p in [LIGHT, DARK] {
        for (ink, ground) in [
            (p.text, p.card),
            (p.text, p.page),
            (p.text, p.accent_soft),
            (p.muted, p.card),
            (p.muted, p.page),
            (p.on_accent, p.accent),
        ] {
            let (a, b) = (luminance(ink), luminance(ground));
            let contrast = (a.max(b) + 0.05) / (a.min(b) + 0.05);
            assert!(contrast >= 4.5, "{ink} on {ground}: {contrast:.2}");
        }
    }
}

/// Colours that exist as design tokens stay the same as in the apps.
#[test]
fn colours_match_the_design_tokens() {
    let css = std::fs::read_to_string(
        std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
            .join("../../frontend/src/lib/design/generated/tokens.css"),
    )
    .unwrap();
    let block = |start: &str| {
        let rest = &css[css.find(start).unwrap()..];
        rest[..rest.find('}').unwrap()].to_owned()
    };
    let light = block("[data-palette=\"terracotta\"] {\n  --page");
    let dark = block("[data-theme=\"dark\"][data-palette=\"terracotta\"]");
    for (css, p) in [(light, LIGHT), (dark, DARK)] {
        for (token, value) in [
            ("--surface", p.card),
            ("--ink", p.text),
            ("--accent", p.accent),
            ("--accent-soft", p.accent_soft),
            ("--nav-border", p.border),
        ] {
            assert!(
                css.contains(&format!("{token}: {value};")),
                "{token} {value}"
            );
        }
    }
}

/// Writes every example for the pictures (docs/specs/emails.md):
/// `SOCIALHUB_EMAIL_RENDER_DIR=out cargo test -p socialhub-server --lib email::`.
#[test]
fn write_the_examples() {
    let Ok(dir) = std::env::var("SOCIALHUB_EMAIL_RENDER_DIR") else {
        return;
    };
    let s = settings();
    std::fs::create_dir_all(&dir).unwrap();
    for (name, email) in all(&s) {
        let dir = std::path::Path::new(&dir);
        std::fs::write(dir.join(format!("{name}.html")), email.html(&s)).unwrap();
        std::fs::write(
            dir.join(format!("{name}.txt")),
            format!("Subject: {}\n\n{}", email.subject, email.plain(&s)),
        )
        .unwrap();
    }
    for lang in crate::i18n::languages() {
        for (name, html) in optional::example_pages(lang) {
            let file = format!("{lang}-{name}.html");
            std::fs::write(std::path::Path::new(&dir).join(file), html).unwrap();
        }
    }
}

#[test]
fn unsubscribe_links_lead_to_the_servers_own_address() {
    let with = |own: Option<&str>, development| Settings {
        email_links_url: own.map(Into::into),
        development,
        ..settings()
    };
    let s = with(Some("https://api.example.org/api"), false);
    assert!(optional::problem(&s).is_none());
    let link = optional::Links::example(&s, optional::Kind::PlanReminders).unsubscribe;
    assert!(link.starts_with("https://api.example.org/api/email/unsubscribe/plan-reminders/"));
    // The web app's address would show the app and unsubscribe nobody: nothing is sent instead.
    for missing in [None, Some(""), Some("/api")] {
        assert!(optional::problem(&with(missing, false)).is_some());
        assert!(optional::problem(&with(missing, true)).is_none());
    }
}

#[test]
fn the_free_month_reminder_names_the_price_of_plus() {
    let mut s = settings();
    s.billing.prices.plus.month = 350;
    for (lang, price) in [
        ("en", "Plus is €3.50 a month."),
        ("de", "Plus kostet 3,50 € im Monat."),
    ] {
        let text = crate::billing::promo_email(lang, &s, chrono::Utc::now()).plain(&s);
        assert!(text.contains(price), "{text}");
    }
}
