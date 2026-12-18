//! Platform detection for scanned, pasted or typed contact links. Offline only: opaque codes
//! (WhatsApp `wa.me/qr/…`, Signal `#eu/…`, Telegram contact tokens) never yield a phone number
//! or username. `raw` is always kept exactly as scanned. This is the shared-core version of the
//! web demo's `frontend/src/lib/contact-links.ts`; the rules match it.
use serde_json::{json, Map, Value};

pub const MAX_LINK_LENGTH: usize = 3000;
/// Messenger priority for Message and Invite: end-to-end encrypted first.
pub const MESSENGER_PRIORITY: [&str; 4] = ["signal", "whatsapp", "telegram", "instagram"];
pub const PLATFORMS: [&str; 6] = [
    "instagram",
    "whatsapp",
    "signal",
    "telegram",
    "link",
    "text",
];

const SAFE_SCHEMES: [&str; 5] = ["http", "https", "tel", "mailto", "sms"];
const INSTAGRAM_HOSTS: [&str; 5] = [
    "instagram.com",
    "www.instagram.com",
    "m.instagram.com",
    "instagr.am",
    "www.instagr.am",
];
const INSTAGRAM_RESERVED: [&str; 24] = [
    "p",
    "reel",
    "reels",
    "tv",
    "explore",
    "accounts",
    "direct",
    "about",
    "legal",
    "developer",
    "web",
    "s",
    "share",
    "stories",
    "challenge",
    "emails",
    "privacy",
    "session",
    "ar",
    "qr",
    "oauth",
    "api",
    "static",
    "graphql",
];
const WHATSAPP_HOSTS: [&str; 6] = [
    "wa.me",
    "www.wa.me",
    "api.whatsapp.com",
    "whatsapp.com",
    "www.whatsapp.com",
    "web.whatsapp.com",
];
const TELEGRAM_HOSTS: [&str; 6] = [
    "t.me",
    "www.t.me",
    "telegram.me",
    "www.telegram.me",
    "telegram.dog",
    "www.telegram.dog",
];
const TELEGRAM_RESERVED: [&str; 25] = [
    "joinchat",
    "addstickers",
    "addemoji",
    "addtheme",
    "addlist",
    "setlanguage",
    "share",
    "proxy",
    "socks",
    "c",
    "s",
    "iv",
    "bg",
    "login",
    "confirmphone",
    "invoice",
    "boost",
    "contact",
    "m",
    "giftcode",
    "nft",
    "k",
    "a",
    "z",
    "addstickers",
];

pub(crate) fn instagram_username(v: &str) -> bool {
    (1..=30).contains(&v.len())
        && v.bytes()
            .all(|b| b.is_ascii_alphanumeric() || b == b'.' || b == b'_')
}
pub(crate) fn telegram_username(v: &str) -> bool {
    let b = v.as_bytes();
    (4..=32).contains(&b.len())
        && b[0].is_ascii_alphabetic()
        && b.iter().all(|c| c.is_ascii_alphanumeric() || *c == b'_')
}
pub(crate) fn signal_username(v: &str) -> bool {
    let Some((name, digits)) = v.rsplit_once('.') else {
        return false;
    };
    let nb = name.as_bytes();
    (3..=32).contains(&nb.len())
        && (nb[0].is_ascii_alphabetic() || nb[0] == b'_')
        && nb.iter().all(|c| c.is_ascii_alphanumeric() || *c == b'_')
        && (2..=9).contains(&digits.len())
        && digits.bytes().all(|c| c.is_ascii_digit())
}
/// `+` and 6–15 digits, or nothing.
pub fn digits_to_phone(value: &str) -> Option<String> {
    let d = value.strip_prefix('+').unwrap_or(value);
    ((6..=15).contains(&d.len()) && d.bytes().all(|b| b.is_ascii_digit())).then(|| format!("+{d}"))
}

fn known_host(host: &str) -> bool {
    INSTAGRAM_HOSTS.contains(&host)
        || WHATSAPP_HOSTS.contains(&host)
        || TELEGRAM_HOSTS.contains(&host)
        || matches!(
            host,
            "ig.me" | "chat.whatsapp.com" | "signal.me" | "signal.group"
        )
}

/// Scheme-less text counts only for known hosts, `www.` or a path, so a typed handle such as
/// `marco.makes` stays a handle.
fn to_url(text: &str) -> Option<url::Url> {
    let value = text.trim();
    if value.is_empty() || value.chars().any(char::is_whitespace) {
        return None;
    }
    let scheme_end = value.find(':');
    let has_scheme = scheme_end.is_some_and(|i| {
        let scheme = &value[..i];
        !scheme.is_empty()
            && scheme.as_bytes()[0].is_ascii_alphabetic()
            && scheme
                .bytes()
                .all(|b| b.is_ascii_alphanumeric() || b"+.-".contains(&b))
            // host:port without a scheme, e.g. "example.org:8080/x"
            && !(scheme.contains('.') && value[i + 1..].starts_with(|c: char| c.is_ascii_digit()))
    });
    if has_scheme {
        return url::Url::parse(value).ok();
    }
    let host_end = value.find(['/', '?', '#', ':']).unwrap_or(value.len());
    let host = &value[..host_end];
    let labels: Vec<&str> = host.split('.').collect();
    if labels.len() < 2
        || labels.iter().any(|l| {
            l.is_empty()
                || !l
                    .bytes()
                    .all(|b| b.is_ascii_alphanumeric() || b"-_".contains(&b))
        })
    {
        return None;
    }
    let lower = host.to_ascii_lowercase();
    let has_rest = host_end < value.len() && value[host_end..].len() > 1;
    if known_host(&lower)
        || lower.ends_with(".t.me")
        || lower.starts_with("www.")
        || (has_rest && !value[host_end..].starts_with(':'))
    {
        return url::Url::parse(&format!("https://{value}")).ok();
    }
    None
}

fn segments(url: &url::Url) -> Vec<String> {
    url.path_segments()
        .map(|s| {
            s.filter(|p| !p.is_empty())
                .map(|p| percent_decode(p).unwrap_or_else(|| p.to_owned()))
                .collect()
        })
        .unwrap_or_default()
}
/// Path percent-decoding (`+` stays `+`, unlike form encoding); invalid UTF-8 keeps the raw text.
fn percent_decode(p: &str) -> Option<String> {
    let b = p.as_bytes();
    let mut out = Vec::with_capacity(b.len());
    let mut i = 0;
    while i < b.len() {
        if b[i] == b'%' && i + 2 < b.len() {
            let hex = std::str::from_utf8(&b[i + 1..i + 3]).ok()?;
            out.push(u8::from_str_radix(hex, 16).ok()?);
            i += 3;
        } else {
            out.push(b[i]);
            i += 1;
        }
    }
    String::from_utf8(out).ok()
}
fn query(url: &url::Url, name: &str) -> String {
    url.query_pairs()
        .find(|(k, _)| k == name)
        .map(|(_, v)| v.into_owned())
        .unwrap_or_default()
}

fn result(raw: &str, platform: &str, kind: &str, href: Option<String>, label: &str) -> Value {
    json!({"platform":platform,"kind":kind,"raw":raw,"href":href,"label":label})
}
fn with(mut v: Value, extra: &[(&str, &str)]) -> Value {
    for (k, x) in extra {
        v[*k] = json!(x);
    }
    v
}
fn web(url: &url::Url) -> bool {
    matches!(url.scheme(), "http" | "https")
}

fn bluesky_handle(value: &str) -> bool {
    let Some((_, top)) = value.rsplit_once('.') else {
        return false;
    };
    value.len() <= 199
        && top.starts_with(|c: char| c.is_ascii_alphabetic())
        && value.split('.').all(|label| {
            (1..=63).contains(&label.len())
                && !label.starts_with('-')
                && !label.ends_with('-')
                && label
                    .bytes()
                    .all(|b| b.is_ascii_alphanumeric() || b == b'-')
        })
}

fn mastodon_profile(raw: &str, name: &str, host: &str) -> Option<Value> {
    let host = host.to_ascii_lowercase();
    if !(1..=30).contains(&name.len())
        || !name.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'_')
        || !bluesky_handle(&host)
        || name.len() + host.len() > 198
        || [
            "youtube.com",
            "threads.net",
            "threads.com",
            "tiktok.com",
            "medium.com",
        ]
        .iter()
        .any(|domain| {
            host == *domain || host.strip_suffix(*domain).is_some_and(|p| p.ends_with('.'))
        })
    {
        return None;
    }
    let handle = format!("{}@{host}", name.to_ascii_lowercase());
    Some(with(
        result(
            raw,
            "link",
            "mastodon-profile",
            Some(format!("https://{host}/@{name}")),
            &format!("@{handle}"),
        ),
        &[("handle", &handle)],
    ))
}

fn social_profile(raw: &str, url: &url::Url) -> Option<Value> {
    if !web(url) || !url.username().is_empty() || url.password().is_some() || url.port().is_some() {
        return None;
    }
    let host = url.host_str()?;
    let path = segments(url);
    let linkedin = matches!(host, "linkedin.com" | "www.linkedin.com")
        || host.strip_suffix(".linkedin.com").is_some_and(|region| {
            region.len() == 2 && region.bytes().all(|b| b.is_ascii_lowercase())
        });
    let (kind, href, handle, label) = match path.as_slice() {
        [section, slug]
            if linkedin
                && section == "in"
                && (1..=100).contains(&slug.len())
                && slug.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'-') =>
        {
            (
                "linkedin-profile",
                format!("https://www.linkedin.com/in/{slug}/"),
                slug.clone(),
                slug.clone(),
            )
        }
        [username] if matches!(host, "tiktok.com" | "www.tiktok.com" | "m.tiktok.com") => {
            let handle = username.strip_prefix('@')?;
            if !(1..=24).contains(&handle.len())
                || handle.ends_with('.')
                || !handle
                    .bytes()
                    .all(|b| b.is_ascii_alphanumeric() || b"._".contains(&b))
            {
                return None;
            }
            (
                "tiktok-profile",
                format!("https://www.tiktok.com/{username}"),
                handle.to_owned(),
                username.clone(),
            )
        }
        [section, actor] if host == "bsky.app" && section == "profile" => {
            let (handle, label) = if actor.strip_prefix("did:plc:").is_some_and(|id| {
                id.len() == 24
                    && id
                        .bytes()
                        .all(|b| b.is_ascii_lowercase() || (b'2'..=b'7').contains(&b))
            }) {
                (actor.clone(), "Bluesky profile".to_owned())
            } else if bluesky_handle(actor) {
                let handle = actor.to_ascii_lowercase();
                let label = format!("@{handle}");
                (handle, label)
            } else {
                return None;
            };
            (
                "bluesky-profile",
                format!("https://bsky.app/profile/{handle}"),
                handle,
                label,
            )
        }
        [username] if url.scheme() == "https" => {
            return mastodon_profile(raw, username.strip_prefix('@')?, host)
        }
        _ => return None,
    };
    // Older clients can still read and edit these as generic contact links.
    Some(with(
        result(raw, "link", kind, Some(href), &label),
        &[("handle", &handle)],
    ))
}

fn instagram(raw: &str, url: &url::Url) -> Option<Value> {
    let host = url.host_str().unwrap_or("").to_ascii_lowercase();
    let profile = |name: &str| {
        with(
            result(
                raw,
                "instagram",
                "profile",
                Some(format!("https://www.instagram.com/{name}/")),
                &format!("@{name}"),
            ),
            &[("handle", name)],
        )
    };
    if url.scheme() == "instagram" {
        let username = query(url, "username");
        if host == "user" && instagram_username(&username) {
            return Some(profile(&username));
        }
        return Some(with(
            result(raw, "instagram", "app-link", None, "Instagram app link"),
            &[(
                "note",
                "This app-only link can't be opened from the browser.",
            )],
        ));
    }
    if host == "ig.me" {
        let parts = segments(url);
        let first = parts.first().map(String::as_str).unwrap_or("");
        let username = if first == "m" {
            parts.get(1).map(String::as_str).unwrap_or("")
        } else {
            first
        };
        if !username.is_empty() && first != "j" && instagram_username(username) {
            return Some(profile(username));
        }
        let v = result(
            raw,
            "instagram",
            if first == "j" { "invite" } else { "link" },
            Some(url.to_string()),
            "Instagram link",
        );
        return Some(if first == "j" {
            with(v, &[("note", "Group chat invite, not a person.")])
        } else {
            v
        });
    }
    if !INSTAGRAM_HOSTS.contains(&host.as_str()) || !web(url) {
        return None;
    }
    let parts = segments(url);
    let first = parts.first().cloned().unwrap_or_default();
    let username = if first == "_u"
        || (first == "stories" && parts.get(1).map(String::as_str) != Some("highlights"))
    {
        parts.get(1).cloned().unwrap_or_default()
    } else if INSTAGRAM_RESERVED.contains(&first.to_ascii_lowercase().as_str()) {
        String::new()
    } else {
        first.clone()
    };
    if !username.is_empty() && instagram_username(&username) {
        return Some(profile(&username));
    }
    let kind = if first == "share" {
        "share"
    } else if !first.is_empty() {
        "post"
    } else {
        "link"
    };
    let label = if kind == "share" {
        "Instagram share link"
    } else {
        "Instagram link"
    };
    let v = result(raw, "instagram", kind, Some(url.to_string()), label);
    Some(match kind {
        "share" => with(
            v,
            &[("note", "Opaque share link: it doesn't reveal the username.")],
        ),
        "post" => with(v, &[("note", "Links to a post, not a profile.")]),
        _ => v,
    })
}

fn whatsapp(raw: &str, url: &url::Url) -> Option<Value> {
    let host = url.host_str().unwrap_or("").to_ascii_lowercase();
    let phone_result = |phone: &str, kind: &str| {
        with(
            result(
                raw,
                "whatsapp",
                kind,
                Some(format!("https://wa.me/{}", &phone[1..])),
                phone,
            ),
            &[("phone", phone)],
        )
    };
    if url.scheme() == "whatsapp" {
        return Some(match digits_to_phone(&query(url, "phone")) {
            Some(p) => phone_result(&p, "phone"),
            None => with(
                result(raw, "whatsapp", "app-link", None, "WhatsApp app link"),
                &[(
                    "note",
                    "This app-only link can't be opened from the browser.",
                )],
            ),
        });
    }
    if !web(url) {
        return None;
    }
    if host == "chat.whatsapp.com" {
        return Some(with(
            result(
                raw,
                "whatsapp",
                "group",
                Some(url.to_string()),
                "Group invite",
            ),
            &[("note", "Group invite, not a person.")],
        ));
    }
    if !WHATSAPP_HOSTS.contains(&host.as_str()) {
        return None;
    }
    let parts = segments(url);
    let first = parts.first().map(String::as_str).unwrap_or("");
    let second = parts.get(1).map(String::as_str);
    if host.ends_with("wa.me") {
        if first == "qr" && second.is_some() {
            return Some(with(
                result(raw, "whatsapp", "qr", Some(url.to_string()), "Opaque QR code"),
                &[("note", "Contains no phone number. It stops working if they reset their WhatsApp QR code.")],
            ));
        }
        if first == "message" && second.is_some() {
            return Some(with(
                result(
                    raw,
                    "whatsapp",
                    "business",
                    Some(url.to_string()),
                    "Business message link",
                ),
                &[("note", "Opaque business link: no phone number.")],
            ));
        }
        if first == "c" {
            if let Some(p) = second.and_then(digits_to_phone) {
                return Some(phone_result(&p, "catalog"));
            }
        }
        if let Some(p) = digits_to_phone(first) {
            return Some(phone_result(&p, "phone"));
        }
    }
    if first.is_empty() || first == "send" {
        if let Some(p) = digits_to_phone(&query(url, "phone")) {
            return Some(phone_result(&p, "phone"));
        }
    }
    if first == "channel" {
        return Some(with(
            result(raw, "whatsapp", "channel", Some(url.to_string()), "Channel"),
            &[("note", "Links to a channel, not a person.")],
        ));
    }
    Some(result(
        raw,
        "whatsapp",
        "link",
        Some(url.to_string()),
        "WhatsApp link",
    ))
}

/// A signal.me link as Signal shares it: `https://signal.me/…`. A pasted link without a scheme,
/// with `http://` or with Signal's app scheme `sgnl://` means the same link.
fn signal_https(raw: &str) -> String {
    let link = raw.trim();
    let lower = link.to_ascii_lowercase();
    for prefix in ["sgnl://", "http://"] {
        if lower.starts_with(prefix) {
            return format!("https://{}", &link[prefix.len()..]);
        }
    }
    if lower.starts_with("signal.me/") || lower.starts_with("signal.me#") {
        return format!("https://{link}");
    }
    link.to_owned()
}

fn signal(raw: &str, url: &url::Url) -> Option<Value> {
    let host = url.host_str().unwrap_or("").to_ascii_lowercase();
    if host == "signal.group" && url.scheme() == "https" {
        return Some(with(
            result(raw, "signal", "group", Some(url.to_string()), "Group link"),
            &[("note", "Group link, not a person.")],
        ));
    }
    if host != "signal.me" {
        return None;
    }
    let link = signal_https(raw);
    let Ok(core) = crate::contacts::signal_contact(&link, "") else {
        return Some(with(
            result(
                raw,
                "link",
                "url",
                SAFE_SCHEMES.contains(&url.scheme()).then(|| url.to_string()),
                &host,
            ),
            &[("note", "Doesn't match Signal's https://signal.me/#… link format, so it's saved as a plain link.")],
        ));
    };
    let href = Some(link);
    if let Some(number) = core["signal_number"].as_str() {
        return Some(with(
            result(raw, "signal", "phone", href, number),
            &[("phone", number)],
        ));
    }
    if url.fragment().is_some_and(|f| f.starts_with("eu/")) {
        return Some(with(
            result(raw, "signal", "username-link", href, "Username link"),
            &[("note", "Encrypted username link: it doesn't reveal the username or phone number. It stops working if they reset it.")],
        ));
    }
    Some(with(
        result(raw, "signal", "link", href, "Signal link"),
        &[("note", "Opaque Signal link.")],
    ))
}

fn telegram(raw: &str, url: &url::Url) -> Option<Value> {
    let host = url.host_str().unwrap_or("").to_ascii_lowercase();
    let app = url.scheme() == "tg";
    let username = |name: &str, kind: &str| {
        with(
            result(
                raw,
                "telegram",
                kind,
                Some(format!("https://t.me/{name}")),
                &format!("@{name}"),
            ),
            &[("handle", name)],
        )
    };
    let phone = |value: &str| {
        with(
            result(
                raw,
                "telegram",
                "phone",
                Some(format!("https://t.me/{value}")),
                value,
            ),
            &[("phone", value)],
        )
    };
    let href = (!app).then(|| url.to_string());
    let invite = || {
        with(
            result(raw, "telegram", "invite", href.clone(), "Invite link"),
            &[("note", "Group or channel invite, not a person.")],
        )
    };
    let token = || {
        with(
            result(
                raw,
                "telegram",
                "contact-token",
                href.clone(),
                "Temporary profile link",
            ),
            &[(
                "note",
                "Temporary link: Telegram lets it expire, and it doesn't reveal the username.",
            )],
        )
    };
    if app {
        let domain = query(url, "domain");
        if host == "resolve" && telegram_username(&domain) {
            return Some(username(&domain, "profile"));
        }
        if host == "resolve" {
            if let Some(p) = digits_to_phone(&query(url, "phone")) {
                return Some(phone(&p));
            }
        }
        return Some(match host.as_str() {
            "contact" => token(),
            "join" => invite(),
            _ => with(
                result(raw, "telegram", "app-link", None, "Telegram app link"),
                &[(
                    "note",
                    "This app-only link can't be opened from the browser.",
                )],
            ),
        });
    }
    if !web(url) {
        return None;
    }
    if let Some(sub) = host.strip_suffix(".t.me") {
        if sub != "www" && !sub.contains('.') && telegram_username(sub) {
            return Some(username(sub, "profile"));
        }
    }
    if !TELEGRAM_HOSTS.contains(&host.as_str()) {
        return None;
    }
    let parts = segments(url);
    let first = parts.first().cloned().unwrap_or_default();
    let second = parts.get(1).cloned();
    if first.starts_with('+') {
        return Some(
            digits_to_phone(&first)
                .map(|p| phone(&p))
                .unwrap_or_else(invite),
        );
    }
    if first == "joinchat" {
        return Some(invite());
    }
    if first == "contact" && second.is_some() {
        return Some(token());
    }
    if first == "s" {
        if let Some(s) = second.as_deref().filter(|s| telegram_username(s)) {
            return Some(username(s, "channel"));
        }
    }
    if !TELEGRAM_RESERVED.contains(&first.to_ascii_lowercase().as_str())
        && telegram_username(&first)
    {
        return Some(
            if second
                .as_deref()
                .is_some_and(|s| !s.is_empty() && s.bytes().all(|b| b.is_ascii_digit()))
            {
                with(
                    username(&first, "post"),
                    &[(
                        "note",
                        "Links to a message; saved as its sender's or channel's username.",
                    )],
                )
            } else {
                username(&first, "profile")
            },
        );
    }
    Some(result(
        raw,
        "telegram",
        "link",
        Some(url.to_string()),
        "Telegram link",
    ))
}

fn truncate(value: &str, n: usize) -> String {
    let mut s: String = value.chars().take(n).collect();
    if value.chars().count() > n {
        s.push('…');
    }
    s
}

/// Detect the platform of scanned or pasted text. `None` for empty input.
pub fn parse_contact_link(raw: &str) -> Option<Value> {
    let value = raw.trim();
    if value.is_empty() {
        return None;
    }
    if value.len() > MAX_LINK_LENGTH {
        return Some(with(
            result(raw, "text", "text", None, &truncate(value, 60)),
            &[("note", "Very long text; saved as plain text.")],
        ));
    }
    // Signal's app scheme (`sgnl://signal.me/…`) is read as its https link.
    let sgnl = value
        .get(..16)
        .is_some_and(|p| p.eq_ignore_ascii_case("sgnl://signal.me"))
        && value.get(16..).is_some_and(|r| r.starts_with(['/', '#']));
    if let Some(url) = to_url(&if sgnl {
        signal_https(value)
    } else {
        value.to_owned()
    }) {
        if let Some(v) = instagram(raw, &url)
            .or_else(|| whatsapp(raw, &url))
            .or_else(|| signal(raw, &url))
            .or_else(|| telegram(raw, &url))
            .or_else(|| social_profile(raw, &url))
        {
            return Some(v);
        }
        if SAFE_SCHEMES.contains(&url.scheme()) {
            let label = if matches!(url.scheme(), "tel" | "mailto" | "sms") {
                percent_decode(url.path()).unwrap_or_else(|| url.path().to_owned())
            } else {
                format!(
                    "{}{}",
                    url.host_str().unwrap_or(""),
                    if url.path() == "/" { "" } else { url.path() }
                )
            };
            return Some(result(
                raw,
                "link",
                url.scheme(),
                Some(url.to_string()),
                &label,
            ));
        }
        return Some(with(
            result(raw, "text", "text", None, &truncate(value, 80)),
            &[(
                "note",
                &format!(
                    "Unsupported {}: link; saved as text, not as a link.",
                    url.scheme()
                ),
            )],
        ));
    }
    Some(result(raw, "text", "text", None, &truncate(value, 80)))
}

/// Turn a typed handle or phone number into an account for the chosen platform.
pub fn typed_account(platform: &str, typed: &str) -> Result<Value, String> {
    let value = typed.trim();
    let name = value.trim_start_matches('@');
    let compact: String = value
        .chars()
        .filter(|c| !matches!(c, ' ' | '(' | ')' | '.' | '-'))
        .collect();
    let compact = match compact.strip_prefix("00") {
        Some(rest) => format!("+{rest}"),
        None => compact,
    };
    let phone = compact
        .starts_with('+')
        .then(|| digits_to_phone(&compact))
        .flatten();
    if value.is_empty() {
        return Err("Type a username or phone number.".into());
    }
    match platform {
        "bluesky" => {
            let url = if bluesky_handle(name) {
                to_url(&format!("https://bsky.app/profile/{name}"))
            } else {
                to_url(value)
            };
            url.and_then(|url| social_profile(typed, &url))
                .filter(|parsed| parsed["kind"] == "bluesky-profile")
                .ok_or_else(|| {
                    "Enter a Bluesky handle or profile link, e.g. @name.bsky.social.".into()
                })
        }
        "mastodon" => {
            let parsed = if let Some(url) = to_url(value) {
                social_profile(typed, &url)
            } else {
                name.split_once('@')
                    .and_then(|(name, host)| mastodon_profile(typed, name, host))
            };
            parsed
                .filter(|parsed| parsed["kind"] == "mastodon-profile")
                .ok_or_else(|| {
                    "Enter a Mastodon address or profile link, e.g. @name@mastodon.social.".into()
                })
        }
        "instagram" => {
            if !instagram_username(name) {
                return Err(
                    "Instagram usernames use letters, numbers, dots and underscores (max 30)."
                        .into(),
                );
            }
            Ok(with(
                result(
                    typed,
                    "instagram",
                    "profile",
                    Some(format!("https://www.instagram.com/{name}/")),
                    &format!("@{name}"),
                ),
                &[("handle", name)],
            ))
        }
        "telegram" => {
            if let Some(p) = phone {
                return Ok(with(
                    result(
                        typed,
                        "telegram",
                        "phone",
                        Some(format!("https://t.me/{p}")),
                        &p,
                    ),
                    &[("phone", &p)],
                ));
            }
            if !telegram_username(name) {
                return Err("Telegram usernames start with a letter and have 4–32 letters, numbers or underscores.".into());
            }
            Ok(with(
                result(
                    typed,
                    "telegram",
                    "profile",
                    Some(format!("https://t.me/{name}")),
                    &format!("@{name}"),
                ),
                &[("handle", name)],
            ))
        }
        "whatsapp" => {
            let p = phone
                .ok_or("Type the WhatsApp number with its country code, e.g. +49 151 2345678.")?;
            Ok(with(
                result(
                    typed,
                    "whatsapp",
                    "phone",
                    Some(format!("https://wa.me/{}", &p[1..])),
                    &p,
                ),
                &[("phone", &p)],
            ))
        }
        "signal" => {
            if let Some(p) = phone {
                return Ok(with(
                    result(
                        typed,
                        "signal",
                        "phone",
                        Some(format!("https://signal.me/#p/{p}")),
                        &p,
                    ),
                    &[("phone", &p)],
                ));
            }
            if !signal_username(name) {
                return Err("Signal usernames look like name.42, or type a phone number with its country code.".into());
            }
            Ok(with(
                result(typed, "signal", "username", None, name),
                &[
                    ("handle", name),
                    (
                        "note",
                        "Signal has no public link for a typed username; search it in Signal.",
                    ),
                ],
            ))
        }
        _ => Err("unsupported_platform".into()),
    }
}

/// Two accounts are the same person-link when their raw text or platform identity matches.
pub fn same_account(a: &Value, b: &Value) -> bool {
    let raw = |v: &Value| v["raw"].as_str().unwrap_or("").trim().to_owned();
    if raw(a) == raw(b) {
        return true;
    }
    if a["platform"] != b["platform"] || (a["platform"] == "link" && a["kind"] != b["kind"]) {
        return false;
    }
    match (a["handle"].as_str(), b["handle"].as_str()) {
        (Some(x), Some(y)) => x.eq_ignore_ascii_case(y),
        _ => a["phone"]
            .as_str()
            .is_some_and(|p| Some(p) == b["phone"].as_str()),
    }
}

/// The preferred messenger account (Signal → WhatsApp → Telegram → Instagram).
pub fn preferred_messenger(accounts: &[Value]) -> Option<&Value> {
    MESSENGER_PRIORITY
        .iter()
        .find_map(|p| accounts.iter().find(|a| a["platform"] == *p))
}

/// Keys of the ways to reach a contact that the owner can put in order.
pub const REACH_KEYS: [&str; 9] = [
    "signal",
    "whatsapp",
    "telegram",
    "instagram",
    "bluesky",
    "mastodon",
    "phone",
    "email",
    "other",
];

/// The messenger "Message" opens: the leftmost in the owner's order (`order`: a JSON array of
/// platform keys), else Signal → WhatsApp → Telegram → Instagram. Keys missing from the order
/// come after the listed ones, in the default order.
pub fn preferred_messenger_ordered<'a>(accounts: &'a [Value], order: &Value) -> Option<&'a Value> {
    let listed = order
        .as_array()
        .into_iter()
        .flatten()
        .filter_map(Value::as_str);
    listed
        .chain(MESSENGER_PRIORITY.iter().copied())
        .find_map(|p| {
            MESSENGER_PRIORITY
                .contains(&p)
                .then(|| accounts.iter().find(|a| a["platform"] == p))
                .flatten()
        })
}

/// Keys allowed on a stored linked account.
pub fn sanitize_account(v: &Value) -> Option<Map<String, Value>> {
    let o = v.as_object()?;
    let mut out = Map::new();
    for k in [
        "platform", "kind", "raw", "href", "label", "handle", "phone", "note",
    ] {
        if let Some(x) = o.get(k).filter(|x| !x.is_null()) {
            out.insert(k.into(), x.clone());
        }
    }
    Some(out)
}

#[cfg(test)]
mod tests {
    use super::*;
    fn p(raw: &str) -> Value {
        parse_contact_link(raw).unwrap()
    }

    /// Every form Signal shares (a username link with its long `#eu/` hash, a phone link, the
    /// same pasted without a scheme, with `http://` or with the app's `sgnl://`, a typed
    /// username, a typed number) is a Signal account the private profile stores.
    #[test]
    fn owner_order_decides_the_messenger() {
        let accounts = vec![
            json!({"platform":"signal","label":"s"}),
            json!({"platform":"instagram","label":"i"}),
        ];
        let first = |order: Value| {
            preferred_messenger_ordered(&accounts, &order).unwrap()["platform"].clone()
        };
        assert_eq!(first(json!([])), "signal");
        assert_eq!(first(json!(["phone", "instagram", "signal"])), "instagram");
        assert_eq!(first(json!(["instagram"])), "instagram");
    }

    #[test]
    fn every_signal_form_is_a_signal_account_the_profile_stores() {
        let hash = "Zq3n0wW1g8yVb7Hc2mKx5pLr9tUaE4sDjQf6Nh-_iYoBvTzCkGlXuSe1RdA0Ow2JrjWhp528GHd66K6gLGm5AhKSrzpZ3xS9g";
        for (raw, kind) in [
            (format!("https://signal.me/#eu/{hash}"), "username-link"),
            (format!("signal.me/#eu/{hash}"), "username-link"),
            (format!("  http://signal.me/#eu/{hash}\n"), "username-link"),
            (format!("sgnl://signal.me/#eu/{hash}"), "username-link"),
            ("https://signal.me/#p/+491512345678".into(), "phone"),
            ("signal.me/#p/+491512345678".into(), "phone"),
        ] {
            let parsed = p(&raw);
            assert_eq!(
                (parsed["platform"].as_str(), parsed["kind"].as_str()),
                (Some("signal"), Some(kind)),
                "{raw}"
            );
            let href = parsed["href"].as_str().unwrap();
            assert!(href.starts_with("https://signal.me/#"), "{href}");
            crate::contact_model::validate_account(&parsed).unwrap();
        }
        for typed in [
            "name.01",
            "@name.01",
            "Robin_42.123",
            "+49 151 2345678",
            "0049 151 2345678",
        ] {
            let parsed = typed_account("signal", typed).unwrap();
            assert_eq!(parsed["platform"], "signal", "{typed}");
            crate::contact_model::validate_account(&parsed).unwrap();
        }
        // An explicit port is still not Signal's link format.
        assert_eq!(p("https://signal.me:443/#p/+1")["platform"], "link");
    }

    #[test]
    fn social_profile_codes_keep_a_compatible_link_record() {
        let linkedin = p("https://www.linkedin.com/in/socialhub-example/?fromQR=1");
        assert_eq!(linkedin["platform"], "link");
        assert_eq!(linkedin["kind"], "linkedin-profile");
        assert_eq!(
            linkedin["href"],
            "https://www.linkedin.com/in/socialhub-example/"
        );
        assert!(same_account(
            &linkedin,
            &p("de.linkedin.com/in/SocialHub-Example")
        ));
        assert!(!same_account(
            &linkedin,
            &p("https://www.tiktok.com/@socialhub")
        ));
        assert_eq!(
            p("https://www.tiktok.com/@socialhub.example?lang=en")["kind"],
            "tiktok-profile"
        );
        assert_eq!(
            p("https://bsky.app/profile/SocialHub.Example")["href"],
            "https://bsky.app/profile/socialhub.example"
        );
        assert_eq!(
            p("https://bsky.app/profile/did:plc:abcdefghijklmnopqrstuvwx")["kind"],
            "bluesky-profile"
        );
        for raw in [
            "https://linkedin.com.example.org/in/socialhub-example",
            "https://other@linkedin.com/in/socialhub-example",
            "https://www.linkedin.com/company/socialhub-example",
            "https://www.tiktok.com/@socialhub.example/video/1",
            "https://vm.tiktok.com/some-code/",
            "https://bsky.app/profile/socialhub.example/post/1",
        ] {
            assert_eq!(p(raw)["kind"], "https");
        }
    }

    #[test]
    fn mastodon_and_bluesky_account_addresses_resolve_to_profile_links() {
        let link = p("https://social.example.org/@robin?from=qr");
        assert_eq!(link["kind"], "mastodon-profile");
        assert_eq!(link["href"], "https://social.example.org/@robin");
        assert_eq!(link["handle"], "robin@social.example.org");
        assert!(same_account(
            &link,
            &typed_account("mastodon", "@Robin@Social.Example.org").unwrap()
        ));
        assert!(!same_account(&link, &p("https://mastodon.social/@robin")));
        assert_eq!(p("https://www.youtube.com/@robin")["kind"], "https");
        assert_eq!(p("https://social.example.org/@robin/1234")["kind"], "https");
        assert_eq!(
            typed_account("bluesky", "@Robin.Bsky.Social").unwrap()["href"],
            "https://bsky.app/profile/robin.bsky.social"
        );
    }
    #[test]
    fn scanned_links_match_the_web_demo_rules() {
        let ig = p("https://www.instagram.com/robin.sketches.demo?igsh=ZXhhbXBsZQ==&utm_source=qr");
        assert_eq!(
            (ig["platform"].as_str(), ig["handle"].as_str()),
            (Some("instagram"), Some("robin.sketches.demo"))
        );
        assert_eq!(p("instagram.com/p/abc")["kind"], "post");
        assert_eq!(p("https://www.instagram.com/share/AbC")["kind"], "share");
        let wa = p("https://wa.me/4915123456789");
        assert_eq!(
            (wa["kind"].as_str(), wa["phone"].as_str()),
            (Some("phone"), Some("+4915123456789"))
        );
        let qr = p("https://wa.me/qr/ABCDEF");
        assert_eq!(qr["kind"], "qr");
        assert!(qr.get("phone").is_none());
        assert_eq!(
            p("https://api.whatsapp.com/send?phone=491511234567")["phone"],
            "+491511234567"
        );
        assert_eq!(p("https://chat.whatsapp.com/Invite")["kind"], "group");
        let s = p("https://signal.me/#eu/ZXhhbXBsZS1vcGFxdWU");
        assert_eq!(
            (s["platform"].as_str(), s["kind"].as_str()),
            (Some("signal"), Some("username-link"))
        );
        assert!(s.get("phone").is_none());
        assert_eq!(p("https://signal.me/#p/+491234567")["phone"], "+491234567");
        assert_eq!(p("https://signal.me:443/#p/+1")["platform"], "link");
        assert_eq!(p("https://t.me/robin_demo")["handle"], "robin_demo");
        assert_eq!(p("t.me/joinchat/abc")["kind"], "invite");
        assert_eq!(p("https://t.me/+4915123456789")["phone"], "+4915123456789");
        assert_eq!(p("https://t.me/contact/token")["kind"], "contact-token");
        assert_eq!(p("https://robin_demo.t.me")["handle"], "robin_demo");
        assert_eq!(p("tg://resolve?domain=robin_demo")["handle"], "robin_demo");
        assert_eq!(p("https://example.org/me")["platform"], "link");
        assert_eq!(p("marco.makes")["platform"], "text");
        assert_eq!(p("javascript:alert(1)")["platform"], "text");
        assert!(parse_contact_link("  ").is_none());
    }
    #[test]
    fn typed_accounts_and_priority() {
        assert_eq!(
            typed_account("signal", "+49 151 2345678").unwrap()["phone"],
            "+491512345678"
        );
        assert_eq!(
            typed_account("signal", "robin.42").unwrap()["kind"],
            "username"
        );
        assert!(typed_account("signal", "robin").is_err());
        assert!(typed_account("whatsapp", "robin").is_err());
        assert_eq!(
            typed_account("instagram", "@robin.demo").unwrap()["handle"],
            "robin.demo"
        );
        assert_eq!(
            typed_account("telegram", "0049151234567").unwrap()["phone"],
            "+49151234567"
        );
        let accounts = vec![
            p("https://www.instagram.com/robin.demo"),
            p("https://t.me/robin_demo"),
            p("https://wa.me/4915123456789"),
        ];
        assert_eq!(
            preferred_messenger(&accounts).unwrap()["platform"],
            "whatsapp"
        );
        let mut with_signal = accounts.clone();
        with_signal.push(p("https://signal.me/#p/+491234567"));
        assert_eq!(
            preferred_messenger(&with_signal).unwrap()["platform"],
            "signal"
        );
        assert!(same_account(
            &p("https://t.me/Robin_Demo"),
            &p("t.me/robin_demo")
        ));
    }
}
