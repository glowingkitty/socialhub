//! Every abuse limit in one place (docs/specs/rate-limits.md): the numbers for guests (device
//! accounts without email), accounts and guest traffic per client IP, the payload caps, and a
//! fixed-window counter over Dragonfly for windows of one minute, one hour and one day.
//!
//! Counters fail open like [`crate::security::rate`]: a cache outage must not take messaging
//! down. Durable caps that must hold (the guest accept cap) stay in PostgreSQL.
use crate::{
    error::{ApiError, Result},
    security::hash,
    state::{Account, AppState},
};
use axum::{
    extract::{ConnectInfo, FromRequestParts},
    http::{request::Parts, HeaderMap},
};
use serde::{Deserialize, Serialize};
use std::net::{IpAddr, SocketAddr};

pub const MINUTE: u64 = 60;
pub const HOUR: u64 = 3600;
pub const DAY: u64 = 86_400;

/// Allowed events per window; `None` means no limit for that window.
#[derive(Clone, Copy, Debug, Default, Deserialize, Serialize, PartialEq, Eq)]
#[serde(default, deny_unknown_fields)]
pub struct Window {
    pub minute: Option<u32>,
    pub hour: Option<u32>,
    pub day: Option<u32>,
}
impl Window {
    pub const fn new(minute: Option<u32>, hour: Option<u32>, day: Option<u32>) -> Self {
        Self { minute, hour, day }
    }
    fn rules(&self) -> impl Iterator<Item = (u64, u32)> {
        [(MINUTE, self.minute), (HOUR, self.hour), (DAY, self.day)]
            .into_iter()
            .filter_map(|(len, limit)| limit.map(|l| (len, l)))
    }
}

/// Limits for one kind of identity (guest or account).
#[derive(Clone, Debug, Deserialize, Serialize, PartialEq, Eq)]
#[serde(deny_unknown_fields)]
pub struct Tier {
    /// Chat messages of kind `application` (MLS commits and welcomes are not counted).
    pub messages: Window,
    /// New connection requests sent: QR scans and `POST /connections/request`.
    pub connection_requests: Window,
    /// New QR code slots issued (`POST /connections/code`); repeated calls inside the same
    /// 25-second slot return the same code and are not counted.
    pub qr_codes: Window,
    /// Posts and replies created (`POST /posts`), any audience. Guests cannot post.
    #[serde(default = "default_posts")]
    pub posts: Window,
    /// Reports filed (`POST /reports`).
    #[serde(default = "default_reports")]
    pub reports: Window,
    /// Private profiles fetched (`GET /profile/private?code=…` and
    /// `GET /profile/private/{owner_id}`), counted before the code or relation is checked.
    #[serde(default = "default_profile_fetches")]
    pub profile_fetches: Window,
    /// Private profile versions published (`PUT /profile/private`).
    #[serde(default = "default_profile_updates")]
    pub profile_updates: Window,
}
fn default_profile_fetches() -> Window {
    Window::new(Some(20), Some(200), Some(1000))
}
fn default_profile_updates() -> Window {
    Window::new(Some(10), Some(120), Some(500))
}
fn default_guest_profile_fetches() -> Window {
    Window::new(Some(60), Some(600), Some(3000))
}
fn default_posts() -> Window {
    Window::new(Some(10), Some(120), Some(500))
}
fn default_reports() -> Window {
    Window::new(Some(5), Some(30), Some(100))
}

/// Limits per client IP. They apply to guests only, plus the unauthenticated username check.
#[derive(Clone, Debug, Deserialize, Serialize, PartialEq, Eq)]
#[serde(deny_unknown_fields)]
pub struct IpTier {
    pub guest_messages: Window,
    pub guest_connection_requests: Window,
    /// Each of registration-challenge and register, counted separately.
    pub guest_registrations: Window,
    pub username_checks: Window,
    /// Private profile fetches by guests from one address.
    #[serde(default = "default_guest_profile_fetches")]
    pub guest_profile_fetches: Window,
}

#[derive(Clone, Debug, Deserialize, Serialize, PartialEq, Eq)]
#[serde(default, deny_unknown_fields)]
pub struct Limits {
    /// Prefix of the counter keys, so test servers sharing one Dragonfly do not interfere.
    pub namespace: String,
    pub guest: Tier,
    pub account: Tier,
    pub per_ip: IpTier,
    /// Largest `mls_message` (decoded bytes) a guest may send; small enough that files cannot
    /// travel inline.
    pub guest_message_bytes: usize,
    pub account_message_bytes: usize,
    /// Largest signed peer card (canonical JSON bytes). 8 KiB fits a 40-character name plus the
    /// largest padded mutual-connection hint list (224 hints, about 5.5 KiB in total), well
    /// under the 16 KiB guest message cap.
    pub peer_card_bytes: usize,
    /// Largest signed private profile packet (canonical JSON bytes). 112 KiB fits the client's
    /// 72 KiB padded plaintext (a 48 KiB photo, messengers, address, note) after base64.
    pub private_profile_bytes: usize,
    /// Durable cap (PostgreSQL) on connections a guest takes part in per UTC day, sent or
    /// accepted; the same number as the guest's daily connection requests.
    pub guest_daily_connections: i64,
}
impl Default for Limits {
    fn default() -> Self {
        Self {
            namespace: String::new(),
            guest: Tier {
                messages: Window::new(Some(30), Some(300), Some(1000)),
                connection_requests: Window::new(None, None, Some(20)),
                qr_codes: Window::new(Some(10), Some(200), None),
                posts: Window::new(None, None, Some(0)),
                reports: Window::new(Some(3), Some(10), Some(30)),
                profile_fetches: Window::new(Some(10), Some(100), Some(500)),
                profile_updates: Window::new(Some(5), Some(60), Some(200)),
            },
            account: Tier {
                messages: Window::new(Some(60), Some(1500), Some(5000)),
                connection_requests: Window::new(None, None, Some(100)),
                qr_codes: Window::new(Some(20), Some(400), None),
                posts: default_posts(),
                reports: default_reports(),
                profile_fetches: default_profile_fetches(),
                profile_updates: default_profile_updates(),
            },
            per_ip: IpTier {
                guest_messages: Window::new(Some(120), Some(1200), Some(5000)),
                guest_connection_requests: Window::new(None, None, Some(60)),
                guest_registrations: Window::new(None, Some(20), None),
                username_checks: Window::new(Some(30), None, None),
                guest_profile_fetches: default_guest_profile_fetches(),
            },
            guest_message_bytes: 16 * 1024,
            account_message_bytes: 256_000,
            peer_card_bytes: 12288,
            private_profile_bytes: 112 * 1024,
            guest_daily_connections: 20,
        }
    }
}
impl Limits {
    pub fn tier(&self, actor: &Account) -> &Tier {
        if actor.anonymous() {
            &self.guest
        } else {
            &self.account
        }
    }
    pub fn message_bytes(&self, actor: &Account) -> usize {
        if actor.anonymous() {
            self.guest_message_bytes
        } else {
            self.account_message_bytes
        }
    }
}

/// One counted subject: a scope (`message`, `connection`, …), who (an account id or an IP key)
/// and its windows.
pub struct Subject<'a> {
    pub scope: &'a str,
    pub who: &'a str,
    pub window: &'a Window,
}

fn now() -> u64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0)
}

/// Count one event for every subject. If any window is over its limit, the event is not counted
/// anywhere and the request fails with 429 `code` and `Retry-After` (seconds until the longest
/// exceeded window resets).
pub async fn check(s: &AppState, subjects: &[Subject<'_>], code: &'static str) -> Result<()> {
    let now = now();
    let ns = &s.settings.limits.namespace;
    let mut keys = vec![];
    for subject in subjects {
        for (len, limit) in subject.window.rules() {
            let index = now / len;
            let reset = (index + 1) * len - now;
            let key = format!(
                "socialhub:limit:{ns}:{}:{}:{len}:{index}",
                subject.scope, subject.who
            );
            keys.push((key, limit, reset));
        }
    }
    if keys.is_empty() {
        return Ok(());
    }
    let outcome = tokio::time::timeout(std::time::Duration::from_millis(600), async {
        let mut c = s.cache.get_multiplexed_async_connection().await?;
        let mut pipe = redis::pipe();
        pipe.atomic();
        for (key, _, reset) in &keys {
            pipe.incr(key, 1).expire(key, (*reset + 5) as i64).ignore();
        }
        let counts: Vec<i64> = pipe.query_async(&mut c).await?;
        let exceeded = keys
            .iter()
            .zip(&counts)
            .filter(|((_, limit, _), n)| **n > *limit as i64)
            .map(|((_, _, reset), _)| *reset)
            .max();
        if exceeded.is_some() {
            let mut undo = redis::pipe();
            for (key, _, _) in &keys {
                undo.decr(key, 1).ignore();
            }
            let () = undo.query_async(&mut c).await?;
        }
        Ok::<_, redis::RedisError>(exceeded)
    })
    .await;
    if let Ok(Ok(Some(retry))) = outcome {
        return Err(ApiError::new(429, code).retry_after(retry));
    }
    Ok(())
}

/// Count an event for an actor and, for a guest, also for the client IP.
pub async fn check_actor(
    s: &AppState,
    actor: &Account,
    ip: &ClientIp,
    scope: &str,
    window: &Window,
    ip_window: &Window,
    code: &'static str,
) -> Result<()> {
    let ip_key = ip.key();
    let ip_scope = format!("{scope}-ip");
    let mut subjects = vec![Subject {
        scope,
        who: &actor.id,
        window,
    }];
    if actor.anonymous() {
        subjects.push(Subject {
            scope: &ip_scope,
            who: &ip_key,
            window: ip_window,
        });
    }
    check(s, &subjects, code).await
}

/// The client address as seen by the outermost trusted proxy.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ClientIp(pub String);
impl ClientIp {
    /// The counter key for this address: a hash, so raw addresses are not stored.
    pub fn key(&self) -> String {
        hash(format!("socialhub/client-ip/v1/{}", self.0).as_bytes())[..32].to_owned()
    }
}
impl<S: Send + Sync> FromRequestParts<S> for ClientIp {
    type Rejection = std::convert::Infallible;
    async fn from_request_parts(
        parts: &mut Parts,
        _: &S,
    ) -> std::result::Result<Self, Self::Rejection> {
        let peer = parts
            .extensions
            .get::<ConnectInfo<SocketAddr>>()
            .map(|c| c.0.ip());
        Ok(Self(client_ip(&parts.headers, peer)))
    }
}

fn parse_ip(entry: &str) -> Option<IpAddr> {
    let entry = entry.trim().trim_matches('"');
    entry
        .parse::<IpAddr>()
        .ok()
        .or_else(|| entry.parse::<SocketAddr>().ok().map(|a| a.ip()))
        .map(|ip| match ip {
            IpAddr::V6(v6) => v6.to_ipv4_mapped().map(IpAddr::V4).unwrap_or(ip),
            ip => ip,
        })
}

/// Loopback, private, link-local, carrier-grade NAT, unique-local and unspecified addresses:
/// proxies on the way to the server, never a public client.
pub fn internal(ip: &IpAddr) -> bool {
    match ip {
        IpAddr::V4(v4) => {
            let o = v4.octets();
            v4.is_private()
                || v4.is_loopback()
                || v4.is_link_local()
                || v4.is_unspecified()
                || (o[0] == 100 && (64..128).contains(&o[1]))
        }
        IpAddr::V6(v6) => {
            let first = v6.segments()[0];
            v6.is_loopback()
                || v6.is_unspecified()
                || (first & 0xfe00) == 0xfc00
                || (first & 0xffc0) == 0xfe80
        }
    }
}

/// The rightmost `X-Forwarded-For` entry that is not an internal address (each proxy appends
/// the address it saw, so entries to the left of it can be forged by the client); else the
/// rightmost entry; else the TCP peer; else `unknown`.
pub fn client_ip(headers: &HeaderMap, peer: Option<IpAddr>) -> String {
    let entries: Vec<IpAddr> = headers
        .get_all("x-forwarded-for")
        .iter()
        .filter_map(|v| v.to_str().ok())
        .flat_map(|v| v.split(','))
        .filter_map(parse_ip)
        .collect();
    entries
        .iter()
        .rev()
        .find(|ip| !internal(ip))
        .or(entries.last())
        .copied()
        .or(peer)
        .map(|ip| ip.to_string())
        .unwrap_or_else(|| "unknown".into())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn headers(values: &[&str]) -> HeaderMap {
        let mut h = HeaderMap::new();
        for v in values {
            h.append("x-forwarded-for", v.parse().unwrap());
        }
        h
    }

    #[test]
    fn client_ip_takes_the_rightmost_public_forwarded_address() {
        let peer = Some("172.18.0.3".parse().unwrap());
        assert_eq!(
            client_ip(&headers(&["6.6.6.6, 203.0.113.9, 172.18.0.1"]), peer),
            "203.0.113.9"
        );
        assert_eq!(
            client_ip(&headers(&["198.51.100.1", "10.0.0.1, 127.0.0.1"]), peer),
            "198.51.100.1"
        );
        assert_eq!(
            client_ip(&headers(&["10.0.0.1, 192.168.1.2"]), peer),
            "192.168.1.2"
        );
        assert_eq!(
            client_ip(&headers(&["[2001:db8::1]:443, ::ffff:10.0.0.1"]), peer),
            "2001:db8::1"
        );
        assert_eq!(client_ip(&headers(&["garbage"]), peer), "172.18.0.3");
        assert_eq!(client_ip(&HeaderMap::new(), None), "unknown");
        for ip in ["100.64.0.1", "169.254.1.1", "fd00::1", "fe80::1", "::1"] {
            assert!(internal(&ip.parse().unwrap()), "{ip}");
        }
        assert!(!internal(&"8.8.8.8".parse().unwrap()));
    }

    #[test]
    fn ip_keys_do_not_contain_the_address() {
        let key = ClientIp("203.0.113.9".into()).key();
        assert_eq!(key.len(), 32);
        assert!(!key.contains("203"));
    }

    #[test]
    fn guests_have_room_for_everyday_use_and_accounts_have_more() {
        let l = Limits::default();
        let pairs = [
            (l.guest.messages, l.account.messages),
            (l.guest.connection_requests, l.account.connection_requests),
            (l.guest.qr_codes, l.account.qr_codes),
            (l.guest.profile_fetches, l.account.profile_fetches),
            (l.guest.profile_updates, l.account.profile_updates),
        ];
        for (guest, account) in pairs {
            for (g, a) in [
                (guest.minute, account.minute),
                (guest.hour, account.hour),
                (guest.day, account.day),
            ] {
                assert_eq!(g.is_some(), a.is_some());
                if let (Some(g), Some(a)) = (g, a) {
                    assert!(g < a, "guest {g} must be below account {a}");
                }
            }
        }
        // Everyday chatting: a fast typist sends well under 20 messages a minute.
        assert!(l.guest.messages.minute.unwrap() >= 20);
        assert!(l.guest.messages.day.unwrap() >= 500);
        // The share panel issues a new QR slot every 25 s (2.4 per minute, 144 per hour).
        assert!(l.guest.qr_codes.minute.unwrap() >= 5);
        assert!(l.guest.qr_codes.hour.unwrap() >= 144);
        assert!(l.guest.connection_requests.day.unwrap() >= 10);
        // A shared address (a household or a venue's Wi-Fi) holds several guests.
        assert!(l.per_ip.guest_messages.minute.unwrap() >= 3 * l.guest.messages.minute.unwrap());
        assert!(l.guest_message_bytes < l.account_message_bytes);
        // A scan fetches the profile once and may refresh it right after accepting.
        assert!(l.guest.profile_fetches.minute.unwrap() >= l.guest.qr_codes.minute.unwrap());
        assert!(l.private_profile_bytes > 72 * 1024 * 4 / 3);
        assert_eq!(
            Some(l.guest_daily_connections as u32),
            l.guest.connection_requests.day
        );
    }
}
