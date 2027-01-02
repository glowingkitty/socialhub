//! Every email the server sends (docs/specs/emails.md): one layout (`brand.rs`), an HTML and a
//! plain-text version made from the same blocks, and the delivery. No pictures, no fonts or
//! pixels from a server, no contact names and no message content.

pub mod brand;
pub mod optional;
pub mod samples;

use crate::{
    error::{ApiError, Result},
    i18n::t,
    state::{AppState, Settings},
};
use brand::{Palette, DARK, LIGHT};
use serde_json::{json, Value};
use std::fmt::Write as _;

/// The parts of the card, in reading order.
enum Block {
    Text(String),
    /// A one-time code: grouped on screen, copied without a space.
    Code(String),
    /// The email's one action.
    Button {
        label: String,
        url: String,
    },
    /// The muted line under the main thing.
    Small(String),
    /// Commands for the operator, monospaced.
    Commands(String),
}

/// One email. Make it with [`Email::new`] (people) or [`Email::operator`] (the admin).
pub struct Email {
    lang: &'static str,
    subject: String,
    heading: String,
    blocks: Vec<Block>,
    footer: String,
    /// Emails people can turn off carry their unsubscribe links; the others never do.
    optional: Option<optional::Links>,
}

impl Email {
    /// `footer`: in a few words, why the email came.
    pub fn new(lang: &str, subject: String, heading: String, footer: String) -> Self {
        Self {
            lang: crate::i18n::normalize(lang),
            subject,
            heading,
            blocks: vec![],
            footer,
            optional: None,
        }
    }

    /// The usual email: `email.<name>Subject`, `…Heading`, `…Text` and `…Footer`.
    pub fn named(lang: &str, name: &str, args: &[(&str, &str)]) -> Self {
        let m = |part: &str| t(lang, &format!("email.{name}{part}"), args);
        Self::new(lang, m("Subject"), m("Heading"), m("Footer")).text(m("Text"))
    }

    pub fn text(mut self, text: String) -> Self {
        if !text.trim().is_empty() {
            self.blocks.push(Block::Text(text));
        }
        self
    }
    pub fn small(mut self, text: String) -> Self {
        self.blocks.push(Block::Small(text));
        self
    }
    pub fn button(mut self, label: String, url: String) -> Self {
        self.blocks.push(Block::Button { label, url });
        self
    }
    pub(crate) fn optional(mut self, links: optional::Links) -> Self {
        self.optional = Some(links);
        self
    }

    /// An email to the server's admin. Operator texts stay English (docs/i18n.md). Paragraphs
    /// are separated by blank lines; lines indented by two spaces are commands.
    pub fn operator(product: &str, subject: &str, body: &str) -> Self {
        let mut email = Self::new(
            crate::i18n::DEFAULT,
            subject.to_owned(),
            capitalised(&subject.replacen(&format!("{product}: "), "", 1)),
            "You get this email because you run this server.".into(),
        );
        for paragraph in body.trim().split("\n\n") {
            let mut lines: Vec<&str> = vec![];
            let mut commands = false;
            for line in paragraph.lines().filter(|l| !l.trim().is_empty()) {
                let command = line.starts_with("  ");
                if command != commands && !lines.is_empty() {
                    email.blocks.push(operator_block(commands, &lines));
                    lines.clear();
                }
                commands = command;
                lines.push(if command { line.trim() } else { line });
            }
            if !lines.is_empty() {
                email.blocks.push(operator_block(commands, &lines));
            }
        }
        email
    }

    /// Mark an example (`samples.rs`), so nobody takes it for a real one.
    fn example(mut self) -> Self {
        self.subject = format!("[Test] {}", self.subject);
        self
    }

    fn code(&self) -> Option<&str> {
        self.blocks.iter().find_map(|b| match b {
            Block::Code(code) => Some(code.as_str()),
            _ => None,
        })
    }

    /// The first line of the plain text. With a code it is "Your login code: 482916", so mail
    /// apps find the code and it is easy to read out.
    fn opening(&self) -> String {
        match self.code() {
            Some(code) => format!("{}: {code}", self.heading),
            None => self.heading.clone(),
        }
    }

    /// The plain-text version, always sent next to the HTML.
    pub fn plain(&self, s: &Settings) -> String {
        let mut out = self.opening();
        for block in &self.blocks {
            let part = match block {
                Block::Text(x) | Block::Small(x) | Block::Commands(x) => x.clone(),
                Block::Button { label, url } => format!("{label}:\n{url}"),
                Block::Code(_) => continue,
            };
            let _ = write!(out, "\n\n{part}");
        }
        let _ = write!(out, "\n\n-- \n{}\n", self.footer);
        for (label, url) in self.links(s) {
            let _ = writeln!(out, "{label}: {url}");
        }
        out.replace('\u{ad}', "")
    }

    /// The footer's links: unsubscribe and email settings (optional emails), Imprint, Privacy.
    fn links(&self, s: &Settings) -> Vec<(String, String)> {
        let label = |key: &str| t(self.lang, &format!("email.{key}"), &[]);
        let mut links = vec![];
        if let Some(o) = &self.optional {
            links.push((label("unsubscribe"), o.unsubscribe.clone()));
            links.push((label("settings"), o.settings.clone()));
        }
        let web = s.web_url().trim_end_matches('/');
        links.push((label("imprint"), format!("{web}{}", brand::IMPRINT)));
        links.push((label("privacy"), format!("{web}{}", brand::PRIVACY)));
        links
    }

    /// The HTML version: tables and inline styles (light), dark colours by media query.
    pub fn html(&self, s: &Settings) -> String {
        let p = &LIGHT;
        let mut card = format!(
            "<h1 class=\"i\" style=\"margin:0 0 10px;font-size:28px;line-height:1.2;font-weight:700;color:{};overflow-wrap:anywhere\">{}</h1>",
            p.text,
            escape(&self.heading)
        );
        let last = self.blocks.len().saturating_sub(1);
        for (i, block) in self.blocks.iter().enumerate() {
            let gap = if i == last { 0 } else { 18 };
            card.push_str(&block.html(gap));
        }
        let links = self
            .links(s)
            .iter()
            .map(|(label, url)| {
                // The dot belongs to the link before it, so a wrapped line never starts with one.
                format!(
                    "<a class=\"m\" href=\"{}\" style=\"color:{};text-decoration:underline;white-space:nowrap\">{}</a>",
                    escape(url),
                    p.muted,
                    escape(label)
                )
            })
            .collect::<Vec<_>>()
            .join(" &middot; ");
        let preheader = match self.blocks.iter().find_map(|b| match b {
            Block::Text(x) => Some(x),
            _ => None,
        }) {
            Some(x) if self.code().is_some() => format!("{}. {x}", self.opening()),
            Some(x) => x.clone(),
            None => self.opening(),
        };
        let product = escape(&s.product_name);
        format!(
            r#"<!DOCTYPE html>
<html lang="{lang}" dir="ltr">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="color-scheme" content="light dark">
<meta name="supported-color-schemes" content="light dark">
<meta name="format-detection" content="telephone=no,date=no,address=no,email=no,url=no">
<title>{subject}</title>
<style>{style}</style>
<!--[if mso]><style>*{{font-family:'Segoe UI',Arial,sans-serif !important}}</style><![endif]-->
<style>{fonts}</style>
</head>
<body class="p" style="margin:0;padding:0;background:{page};-webkit-text-size-adjust:100%">
<div style="display:none;max-height:0;overflow:hidden;mso-hide:all">{preheader}</div>
<table role="presentation" class="p" width="100%" cellpadding="0" cellspacing="0" border="0" bgcolor="{page}" style="background:{page}">
<tr><td align="center" style="padding:30px 12px">
<!--[if mso]><table role="presentation" width="600" cellpadding="0" cellspacing="0"><tr><td><![endif]-->
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="max-width:600px;margin:0 auto;font-family:{font}">
<tr><td style="padding:0 6px 16px">{header}</td></tr>
<tr><td class="c i" bgcolor="{card_bg}" style="background:{card_bg};border:1px solid {border};border-radius:23px;padding:28px 26px;font-family:{font};font-size:16px;line-height:1.5;color:{text}">
{card}
</td></tr>
<tr><td class="m" style="padding:16px 6px 0;font-family:{font};font-size:13px;line-height:1.6;color:{muted}">{footer}<br>{links}</td></tr>
</table>
<!--[if mso]></td></tr></table><![endif]-->
</td></tr>
</table>
</body>
</html>
"#,
            lang = self.lang,
            subject = escape(&self.subject),
            style = style(&DARK),
            fonts = fonts(),
            page = p.page,
            preheader = escape(&preheader.replace('\u{ad}', "")),
            font = brand::FONT,
            header = header(&product, &escape(&brand::letter(&s.product_name))),
            card_bg = p.card,
            border = p.border,
            text = p.text,
            muted = p.muted,
            footer = escape(&self.footer),
        )
    }
}

impl Block {
    fn html(&self, gap: u8) -> String {
        let p = &LIGHT;
        match self {
            Block::Text(x) => format!(
                "<p style=\"margin:0 0 {gap}px;overflow-wrap:anywhere\">{}</p>",
                lines(x)
            ),
            Block::Small(x) => format!(
                "<p class=\"m\" style=\"margin:0 0 {gap}px;font-size:14.5px;color:{}\">{}</p>",
                p.muted,
                lines(x)
            ),
            // Two groups with a gap made by padding: selecting and copying gives plain digits.
            Block::Code(code) => {
                let (a, b) = code.split_at(code.len() / 2);
                format!(
                    "<table role=\"presentation\" width=\"100%\" cellpadding=\"0\" cellspacing=\"0\" border=\"0\" style=\"margin:0 0 {gap}px\"><tr><td class=\"s i\" align=\"center\" bgcolor=\"{bg}\" style=\"background:{bg};border-radius:16px;padding:20px 0;font-family:{font};font-size:42px;line-height:1.5;font-weight:700;letter-spacing:3px;color:{ink};white-space:nowrap;-webkit-user-select:all;user-select:all\">{a}<span style=\"padding-left:14px\">{b}</span></td></tr></table>",
                    bg = p.accent_soft,
                    font = brand::FONT,
                    ink = p.text,
                    a = escape(a),
                    b = escape(b),
                )
            }
            Block::Button { label, url } => format!(
                "<table role=\"presentation\" cellpadding=\"0\" cellspacing=\"0\" border=\"0\" style=\"margin:0 0 {gap}px;border-collapse:separate\"><tr><td class=\"a\" bgcolor=\"{bg}\" style=\"background:{bg};border-radius:999px\"><a class=\"o\" href=\"{url}\" style=\"display:inline-block;padding:13px 24px;font-family:{font};font-size:16px;line-height:1.4;font-weight:600;color:{ink};text-decoration:none\">{label}</a></td></tr></table>",
                bg = p.accent,
                font = brand::FONT,
                ink = p.on_accent,
                url = escape(url),
                label = escape(label),
            ),
            Block::Commands(x) => format!(
                "<table role=\"presentation\" width=\"100%\" cellpadding=\"0\" cellspacing=\"0\" border=\"0\" style=\"margin:0 0 {gap}px;table-layout:fixed\"><tr><td class=\"s i\" bgcolor=\"{bg}\" style=\"background:{bg};border-radius:16px;padding:14px 16px;font-family:ui-monospace,Menlo,Consolas,monospace;font-size:13px;line-height:1.7;color:{ink};word-break:break-word;overflow-wrap:anywhere\">{x}</td></tr></table>",
                bg = p.accent_soft,
                ink = p.text,
                x = lines(x),
            ),
        }
    }
}

fn operator_block(commands: bool, lines: &[&str]) -> Block {
    let text = lines.join("\n");
    if commands {
        Block::Commands(text)
    } else {
        Block::Text(text)
    }
}

fn capitalised(text: &str) -> String {
    let mut chars = text.chars();
    match chars.next() {
        Some(c) => c.to_uppercase().chain(chars).collect(),
        None => String::new(),
    }
}

/// The app icon (36 px, drawn with table cells: nothing to load) and the product name.
fn header(product: &str, letter: &str) -> String {
    format!(
        "<table role=\"presentation\" cellpadding=\"0\" cellspacing=\"0\" border=\"0\"><tr><td width=\"36\" height=\"36\" align=\"center\" valign=\"middle\" bgcolor=\"{ground}\" aria-hidden=\"true\" style=\"width:36px;height:36px;background:{ground};border-radius:10px\"><table role=\"presentation\" align=\"center\" cellpadding=\"0\" cellspacing=\"0\" border=\"0\"><tr><td width=\"22\" height=\"22\" align=\"center\" valign=\"middle\" bgcolor=\"{disc}\" style=\"width:22px;height:22px;background:{disc};border-radius:11px;font-family:{font};font-size:14px;line-height:22px;font-weight:700;color:{ground}\">{letter}</td></tr></table></td><td class=\"i\" style=\"padding-left:10px;font-family:{font};font-size:18px;line-height:1.3;font-weight:600;color:{ink}\">{product}</td></tr></table>",
        ground = brand::LOGO_GROUND,
        disc = brand::LOGO_DISC,
        font = brand::FONT,
        ink = LIGHT.text,
    )
}

/// The dark colours, by class (`p`age, `c`ard, `i`nk, `m`uted, `s`oft, `a`ccent, `o`n accent).
/// Apple Mail and Outlook read the media query; `[data-ogsc]` is Outlook.com's own dark mode.
fn style(d: &Palette) -> String {
    let rules = [
        (".p", format!("background:{}", d.page)),
        (
            ".c",
            format!("background:{};border-color:{}", d.card, d.border),
        ),
        (".i", format!("color:{}", d.text)),
        (".m", format!("color:{}", d.muted)),
        (".s", format!("background:{}", d.accent_soft)),
        (".a", format!("background:{}", d.accent)),
        (".o", format!("color:{}", d.on_accent)),
    ];
    let mut dark = String::new();
    let mut outlook = String::new();
    for (class, rule) in rules {
        let rule = rule.replace(';', " !important;");
        let _ = write!(dark, "{class}{{{rule} !important}}");
        let _ = write!(outlook, "[data-ogsc] {class}{{{rule} !important}}");
    }
    format!(
        ":root{{color-scheme:light dark;supported-color-schemes:light dark}}\n@media (prefers-color-scheme:dark){{{dark}}}\n{outlook}"
    )
}

/// The font inside the email. Its own `<style>`, last: Gmail drops it without losing the rest.
fn fonts() -> &'static str {
    use base64::{engine::general_purpose::STANDARD, Engine};
    static CSS: std::sync::OnceLock<String> = std::sync::OnceLock::new();
    CSS.get_or_init(|| {
        brand::FONTS
            .iter()
            .map(|(weight, bytes)| {
                format!(
                    "@font-face{{font-family:'Lexend Deca';font-weight:{weight};src:url(data:font/woff2;base64,{}) format('woff2')}}",
                    STANDARD.encode(bytes)
                )
            })
            .collect::<Vec<_>>()
            .join("\n")
    })
}

pub(crate) fn escape(text: &str) -> String {
    let mut out = String::with_capacity(text.len());
    for c in text.chars() {
        match c {
            '&' => out.push_str("&amp;"),
            '<' => out.push_str("&lt;"),
            '>' => out.push_str("&gt;"),
            '"' => out.push_str("&quot;"),
            '\'' => out.push_str("&#39;"),
            c => out.push(c),
        }
    }
    out
}
fn lines(text: &str) -> String {
    escape(text.trim()).replace('\n', "<br>")
}

/// What a one-time code is for; the words are `email.<name>…`.
#[derive(Clone, Copy, Debug)]
pub enum Code {
    Signup,
    Login,
    LegacyLogin,
    Recovery,
    Security,
    Delete,
    NewEmail,
}

/// The 6-digit code emails (10 minutes, single use).
pub fn code(lang: &str, product: &str, kind: Code, code: &str) -> Email {
    let (name, footer) = match kind {
        Code::Signup => ("codeSignup", "email.footerIgnore"),
        Code::Login => ("codeLogin", "email.footerIgnore"),
        Code::LegacyLogin => ("codeLegacyLogin", "email.footerIgnore"),
        Code::Recovery => ("codeRecovery", "email.footerIgnore"),
        Code::Security => ("codeSecurity", "email.codeSecurityFooter"),
        Code::Delete => ("codeDelete", "email.codeDeleteFooter"),
        Code::NewEmail => ("codeNewEmail", "email.footerIgnore"),
    };
    let args = [("product", product)];
    let m = |part: &str| t(lang, &format!("email.{name}{part}"), &args);
    let mut email =
        Email::new(lang, m("Subject"), m("Heading"), t(lang, footer, &args)).text(m("Text"));
    email.blocks.push(Block::Code(code.to_owned()));
    email.small(t(lang, "email.codeValid", &[]))
}

/// Someone signed up with an address that has an account.
pub fn existing_account(lang: &str, s: &Settings) -> Email {
    let args = [("product", s.product_name.as_str())];
    let m = |part: &str| t(lang, &format!("email.signupExisting{part}"), &args);
    Email::new(
        lang,
        m("Subject"),
        m("Heading"),
        t(lang, "email.footerIgnore", &[]),
    )
    .text(m("Text"))
    .button(m("Button"), s.web_url().trim_end_matches('/').to_owned())
}

/// Send one email through Brevo, SMTP, or (development only) the local mailbox, where it is
/// written as the file `<id>` with `extra` for the tests.
pub async fn deliver(s: &AppState, to: &str, email: &Email, id: &str, extra: Value) -> Result<()> {
    let unavailable = || ApiError::new(503, "email_delivery_unavailable");
    let set = &s.settings;
    let (subject, plain, html) = (&email.subject, email.plain(set), email.html(set));
    // RFC 8058: mail apps show their own unsubscribe button and POST to the first link.
    let list_headers: Vec<(&'static str, String)> = email
        .optional
        .as_ref()
        .map(|o| {
            vec![
                ("List-Unsubscribe", format!("<{}>", o.unsubscribe)),
                (
                    "List-Unsubscribe-Post",
                    "List-Unsubscribe=One-Click".to_owned(),
                ),
            ]
        })
        .unwrap_or_default();
    if let Some(key) = &set.brevo_api_key {
        let mut credential =
            reqwest::header::HeaderValue::from_str(key).map_err(|_| unavailable())?;
        credential.set_sensitive(true);
        let response = crate::http::builder()
            .timeout(std::time::Duration::from_secs(10))
            .redirect(reqwest::redirect::Policy::none())
            .build()
            .map_err(|_| unavailable())?
            .post("https://api.brevo.com/v3/smtp/email")
            .header("api-key", credential)
            .header("content-type", "application/json")
            .body(brevo_message(set, to, subject, &plain, &html, &list_headers).to_string())
            .send()
            .await
            .map_err(|_| unavailable())?;
        if !response.status().is_success() {
            return Err(unavailable());
        }
    } else if let Some(host) = &set.smtp_host {
        use lettre::{
            message::{header, Mailbox, MultiPart},
            transport::smtp::authentication::Credentials,
            AsyncSmtpTransport, AsyncTransport, Message, Tokio1Executor,
        };
        let from = Mailbox::new(
            Some(set.product_name.clone()),
            set.smtp_from.parse().map_err(|_| unavailable())?,
        );
        let mut message = Message::builder()
            .from(from)
            .to(to.parse().map_err(|_| ApiError::invalid("invalid_email"))?)
            .subject(subject.as_str());
        for (name, value) in list_headers {
            message = message.raw_header(header::HeaderValue::new(
                header::HeaderName::new_from_ascii_str(name),
                value,
            ));
        }
        let message = message
            .multipart(MultiPart::alternative_plain_html(plain, html))
            .map_err(|_| unavailable())?;
        let relay = if set.smtp_tls == "tls" {
            AsyncSmtpTransport::<Tokio1Executor>::relay(host)
        } else {
            AsyncSmtpTransport::<Tokio1Executor>::starttls_relay(host)
        };
        let mut transport = relay
            .map_err(|_| unavailable())?
            .port(set.smtp_port)
            .timeout(Some(std::time::Duration::from_secs(10)));
        if let Some(user) = &set.smtp_user {
            transport = transport.credentials(Credentials::new(
                user.clone(),
                set.smtp_password.clone().unwrap_or_default(),
            ))
        }
        transport
            .build()
            .send(message)
            .await
            .map_err(|_| unavailable())?;
    } else if !set.development {
        return Err(unavailable());
    } else {
        let mut mailbox = json!({"email":to,"subject":subject,"body":plain,"html":html});
        for (name, value) in list_headers {
            mailbox[name] = json!(value);
        }
        if let (Some(m), Some(e)) = (mailbox.as_object_mut(), extra.as_object()) {
            m.extend(e.clone());
        }
        write_mailbox(id, &mailbox.to_string())
            .map_err(|_| ApiError::new(500, "internal_error"))?;
    }
    crate::numbers::add(s, "emails", 1).await;
    Ok(())
}

/// The Brevo request. The sender's name is the product, there is no reply address.
fn brevo_message(
    s: &Settings,
    to: &str,
    subject: &str,
    plain: &str,
    html: &str,
    headers: &[(&'static str, String)],
) -> Value {
    let mut message = json!({
        "sender": {"email": s.smtp_from, "name": s.product_name},
        // Brevo counts opens and clicks without the address (docs/specs/emails.md).
        "to": [{"email": to, "contactPixelTrackingConsent": false}],
        "subject": subject,
        "htmlContent": html,
        "textContent": plain,
    });
    if !headers.is_empty() {
        message["headers"] = headers
            .iter()
            .map(|(name, value)| ((*name).to_owned(), json!(value)))
            .collect::<serde_json::Map<_, _>>()
            .into();
    }
    message
}

/// An operator email to the admin (plain words; ids and commands, never content).
pub(crate) async fn to_admin(
    s: &AppState,
    to: &str,
    (subject, body): (String, String),
    extra: Value,
) -> Result<()> {
    let email = Email::operator(&s.settings.product_name, &subject, &body);
    deliver(s, to, &email, &uuid::Uuid::new_v4().to_string(), extra).await
}

fn write_mailbox(id: &str, content: &str) -> std::io::Result<()> {
    use std::{
        io::Write,
        os::unix::fs::{DirBuilderExt, OpenOptionsExt},
    };
    let dir = std::path::Path::new(".local/development-mailbox");
    std::fs::DirBuilder::new()
        .recursive(true)
        .mode(0o700)
        .create(dir)?;
    std::fs::OpenOptions::new()
        .write(true)
        .create_new(true)
        .mode(0o600)
        .open(dir.join(id))?
        .write_all(content.as_bytes())
}

#[cfg(test)]
mod tests;
