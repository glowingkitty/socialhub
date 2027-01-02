//! Every abuse limit in one place (docs/specs/rate-limits.md): the numbers for guests (device
//! accounts without email), accounts and guest traffic per client IP, the payload caps, and a
//! fixed-window counter over Dragonfly for windows of one minute, one hour and one day.
//!
//! Counters fail open like [`crate::security::rate`]: a cache outage must not take messaging
//! down. Durable caps that must hold (the guest accept cap) stay in PostgreSQL. The abuse-prone
//! actions (signup, guest registration, reports and message requests) use [`check_strict`]
//! instead: when Dragonfly errors or is slow, a small in-process fixed-window counter
//! ([`Fallback`]) keeps limiting them on this server.
use crate::{
    error::{ApiError, Result},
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
    /// QR connections redeemed (a scan's new request or a preview's redeemed connection),
    /// counted both for the person showing the code (by their tier) and for the scanner (by
    /// theirs). Codes are made offline on the device, so issuing one costs nothing
    /// (docs/specs/offline-qr.md); a repeated scan of the same code is not counted.
    pub qr_codes: Window,
    /// Root posts created (`POST /posts`), any audience. Guests cannot post.
    #[serde(default = "default_posts")]
    pub posts: Window,
    /// Comments (replies) created (`POST /posts` with a parent), any audience.
    #[serde(default = "default_comments")]
    pub comments: Window,
    /// Edits of posts and comments (`PUT /posts/{id}`); each public edit is checked again.
    #[serde(default = "default_post_edits")]
    pub post_edits: Window,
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
    /// Custom interest tags checked by the guideline model (`POST /interests/check`); tags that
    /// match a curated interest are not counted.
    #[serde(default = "default_interest_checks")]
    pub interest_checks: Window,
    /// Events created (`POST /posts` with `kind: event`), any audience. Edits are not counted
    /// here but as `item_edits`. Guests cannot create events.
    #[serde(default = "default_events")]
    pub events: Window,
    /// Projects created (`POST /posts` with `kind: project`), any audience.
    #[serde(default = "default_projects")]
    pub projects: Window,
    /// Edits of events and projects (`PUT /items/{id}`); each public edit is checked again.
    #[serde(default = "default_item_edits")]
    pub item_edits: Window,
    /// RSVP changes (`PUT`/`DELETE /events/{id}/rsvp`).
    #[serde(default = "default_rsvps")]
    pub rsvps: Window,
    /// Group chats created (`POST /chats` with `kind: group`). Guests cannot create groups.
    #[serde(default = "default_groups")]
    pub groups: Window,
    /// Group names checked by the guideline model (`POST /chats/group-name/check`).
    #[serde(default = "default_group_checks")]
    pub group_checks: Window,
    /// Scheduled posts created or moved (`POST /posts` with `schedule_at`,
    /// `PUT /scheduled-posts/{id}`): only a short-window guard against scripts (owner, 23 Dec
    /// 2026). What a day allows is the plan's daily quota of the day each post goes out.
    #[serde(default = "default_scheduled_posts")]
    pub scheduled_posts: Window,
}
fn default_scheduled_posts() -> Window {
    Window::new(Some(20), Some(120), None)
}
fn default_groups() -> Window {
    Window::new(Some(3), Some(10), Some(20))
}
fn default_group_checks() -> Window {
    Window::new(Some(10), Some(60), Some(200))
}
/// Most members of a group by the plan of the person who started it, that person included.
#[derive(Clone, Copy, Debug, Deserialize, Serialize, PartialEq, Eq)]
#[serde(deny_unknown_fields)]
pub struct GroupMembersByPlan {
    /// Guests and accounts without a paid plan.
    pub guest: usize,
    pub paid: usize,
}
/// Files, photos, videos and voice messages in chats by the sender's plan (docs/specs/chat-files.md).
#[derive(Clone, Copy, Debug, Deserialize, Serialize, PartialEq, Eq)]
#[serde(deny_unknown_fields)]
pub struct ChatFilesByPlan {
    /// Guests and accounts without a paid plan.
    pub guest: ChatFiles,
    pub paid: ChatFiles,
}
#[derive(Clone, Copy, Debug, Deserialize, Serialize, PartialEq, Eq)]
#[serde(deny_unknown_fields)]
pub struct ChatFiles {
    /// Largest single file (plaintext bytes).
    pub file_bytes: u64,
    /// Most encrypted bytes in a UTC day; `None`: only the account's other limits.
    #[serde(default)]
    pub day_bytes: Option<u64>,
    /// Days the server keeps a file for people who haven't received it yet, at most 30.
    pub days: i64,
}
fn default_group_members() -> usize {
    20
}
fn default_scheduled_waiting() -> i64 {
    100
}
fn default_community_members() -> usize {
    500
}
fn enabled() -> bool {
    true
}
fn default_interest_checks() -> Window {
    Window::new(Some(20), Some(60), Some(200))
}
/// Events and projects are unlimited on paid plans (owner decision, 14 Dec 2026); only this quiet
/// anti-spam cap applies: 10 new a day each.
fn default_events() -> Window {
    Window::new(Some(3), Some(10), Some(10))
}
fn default_projects() -> Window {
    Window::new(Some(3), Some(10), Some(10))
}
fn default_item_edits() -> Window {
    Window::new(Some(10), Some(60), Some(200))
}
fn default_rsvps() -> Window {
    Window::new(Some(30), Some(300), Some(1000))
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
/// A lively thread: a comment every few seconds is plenty; bursts beyond that are spam.
fn default_comments() -> Window {
    Window::new(Some(10), Some(120), Some(500))
}
/// Fixing a typo takes a few tries; edits beyond this are churn (public edits cost a check).
fn default_post_edits() -> Window {
    Window::new(Some(5), Some(30), Some(100))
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
    /// Event answers by guests from one address (a venue's network is shared by many).
    #[serde(default = "default_rsvps")]
    pub guest_rsvps: Window,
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
    /// Largest signed peer card (canonical JSON bytes). 16 KiB fits the names, the largest padded
    /// mutual-connection hint list (224 hints, about 5.5 KiB in total), the private picture and
    /// background manifests, where we met and the padded home address field (1 KiB before
    /// encryption, about 1.8 KiB in the packet; docs/specs/private-profile.md).
    pub peer_card_bytes: usize,
    /// Largest signed private profile packet (canonical JSON bytes). 112 KiB fits the client's
    /// 72 KiB padded plaintext (a 48 KiB photo, messengers, address, note) after base64.
    pub private_profile_bytes: usize,
    /// Durable cap (PostgreSQL) on connections a guest takes part in per UTC day, sent or
    /// accepted; the same number as the guest's daily connection requests.
    pub guest_daily_connections: i64,
    /// Total answered voice/video time per guest per UTC day.
    pub guest_daily_call_minutes: u32,
    /// Most members of one group, the creator and guests included: 20 (owner, 5 Dec 2026). One
    /// value for every group; links stop admitting at it and pending requests wait for room.
    #[serde(default = "default_group_members")]
    pub group_members: usize,
    /// Guest and Plus (off: `None`, every group holds `group_members`): the size follows the plan
    /// of whoever started the group, and guests may start one (docs/specs/group-chats.md).
    #[serde(default)]
    pub group_members_by_plan: Option<GroupMembersByPlan>,
    /// Guest and Plus (off: `None`, guests send no files and everybody else up to
    /// `chat_file_bytes`): what may be sent in chats, and for how long it waits, by plan.
    #[serde(default)]
    pub chat_files_by_plan: Option<ChatFilesByPlan>,
    /// Most active accounts in one community (docs/specs/community-spaces-and-membership.md):
    /// 500 by default. Several devices and channels count once; requests reserve no place.
    #[serde(default = "default_community_members")]
    pub community_members: usize,
    /// Most scheduled posts one account has waiting at once: 100 (owner, 23 Dec 2026).
    #[serde(default = "default_scheduled_waiting")]
    pub scheduled_waiting: i64,
    /// Message requests need a plan, a gift month included (owner, 1 Jan 2027). Off only in
    /// test stacks.
    #[serde(default = "enabled")]
    pub message_requests_need_plan: bool,
    /// Monthly and daily posting quotas per plan (docs/specs/subscriptions.md). They apply on
    /// top of the short-window `posts` limits above. Partial overrides keep the other numbers.
    pub quotas: Quotas,
    /// The launch promo: the first `slots` email-verified signups get `plan` for `days`.
    pub promo: Promo,
    /// Private sticker libraries and the Telegram pack import (docs/specs/stickers.md).
    pub stickers: StickerLimits,
    /// Largest file or voice message in a chat (plaintext bytes; docs/specs/chat-files.md). Sent
    /// in chunks as `chat_file` media objects, kept for `media::CHAT_RETENTION_DAYS`; the daily
    /// allowance and the plan's upload quota still apply.
    #[serde(default = "default_chat_file_bytes")]
    pub chat_file_bytes: u64,
    /// Device-owned history (docs/specs/chat-history.md): the cloud backup cap on stored
    /// ciphertext, messages only and with media, and the largest new-device transfer.
    #[serde(default)]
    pub history: HistoryLimits,
    /// Saved voice message transcripts per account (`transcript` records, end-to-end encrypted).
    #[serde(default = "default_transcripts")]
    pub transcripts: u32,
    /// Voice and video calls (docs/specs/calls.md): calls started, signals, ringing time,
    /// group call sizes.
    pub calls: crate::calls::CallLimits,
    /// Contact invites (single-use signup links for a saved contact) created per account.
    #[serde(default = "default_contact_invites")]
    pub contact_invites: Window,
    pub contact_discovery: ContactDiscoveryLimits,
    /// Profile links (docs/specs/profile-links.md): resets, opens and new chats.
    #[serde(default)]
    pub profile_links: ProfileLinkLimits,
    /// Message requests one account sends to people it hasn't met (docs/specs/message-requests.md).
    /// One request per pair is enforced by the database; this caps how many people per day.
    #[serde(default = "default_message_requests")]
    pub message_requests: Window,
    /// Public People directory pages per address (and per account with a session).
    #[serde(default = "default_directory")]
    pub directory: Window,
    /// Removal requests (DSA Art. 16 notices, open to anyone) per address. No captcha.
    #[serde(default = "default_notices")]
    pub notices: Window,
    /// Group invite links (docs/specs/group-invite-links.md).
    #[serde(default)]
    pub group_links: GroupLinkLimits,
    /// Grouped like pushes (docs/specs/push-notifications.md): after a like pushes, more likes
    /// on the post within this many seconds are counted into one push when it ends.
    #[serde(default = "default_like_push_window")]
    pub like_push_window_seconds: i64,
    /// Floods of new guests into one event (docs/specs/events-projects.md).
    #[serde(default)]
    pub event_guard: crate::event_guard::EventGuard,
    /// Accounts created (signup and guest upgrade) per client address (a keyed hash, in
    /// Dragonfly only, gone when its window ends). Requests with the honoured test-account
    /// secret are not counted.
    #[serde(default = "default_signups_per_ip")]
    pub signups_per_ip: Window,
    /// Guest proof-of-work rises automatically while registrations spike.
    #[serde(default)]
    pub guest_pow: PowSpike,
    /// Lookups that take a secret code or token: connection code inspect, contact invite
    /// inspect, pairing create and lookup.
    #[serde(default)]
    pub lookups: LookupLimits,
}

fn default_signups_per_ip() -> Window {
    // Owner, 27 Dec 2026: a full room behind one address must be able to sign up.
    Window::new(Some(20), Some(100), Some(300))
}

/// Raise the guest registration proof-of-work while registrations spike (owner, 6 Dec 2026).
///
/// Every registration challenge counts in this server's current minute. When a minute has more
/// than `per_minute` of them, the difficulty rises by `step_bits` (once per minute, at most to
/// `max_bits`); after `calm_minutes` minutes without a spike it falls back one step a minute to
/// `anonymous_pow_bits`. Each extra bit doubles the work, so 2 bits make a guest phone wait about
/// four times as long, only during an attack.
#[derive(Clone, Debug, Deserialize, Serialize, PartialEq, Eq)]
#[serde(default, deny_unknown_fields)]
pub struct PowSpike {
    pub per_minute: u32,
    pub step_bits: u8,
    pub max_bits: u8,
    pub calm_minutes: u64,
}
impl Default for PowSpike {
    fn default() -> Self {
        Self {
            per_minute: 120,
            step_bits: 2,
            max_bits: 24,
            calm_minutes: 10,
        }
    }
}

/// Rate limits on lookups that take a secret code (enumeration is impractical, but capped).
#[derive(Clone, Debug, Deserialize, Serialize, PartialEq, Eq)]
#[serde(default, deny_unknown_fields)]
pub struct LookupLimits {
    /// `POST /connections/code/inspect` per device (guests also per address).
    pub code_inspects: Window,
    /// `POST /contact-invites/inspect` per account (guests also per address).
    pub contact_invite_inspects: Window,
    /// `POST /pairing` per client address (no session).
    pub pairing_creates: Window,
    /// `POST /pairing/lookup` per account.
    pub pairing_lookups: Window,
}
impl Default for LookupLimits {
    fn default() -> Self {
        Self {
            code_inspects: Window::new(Some(30), Some(300), Some(1000)),
            contact_invite_inspects: Window::new(Some(10), Some(60), Some(200)),
            pairing_creates: Window::new(Some(10), Some(60), Some(200)),
            pairing_lookups: Window::new(Some(10), Some(60), Some(200)),
        }
    }
}

/// Profile links: one stable code per account; anyone holding it may start a chat.
///
/// New chats are capped per sender (guests also per address) and per link owner, so a leaked
/// link cannot flood someone with new chats. Messages inside a chat keep their usual limits.
#[derive(Clone, Debug, Deserialize, Serialize, PartialEq, Eq)]
#[serde(default, deny_unknown_fields)]
pub struct ProfileLinkLimits {
    /// Codes created or reset per account.
    pub resets: Window,
    /// Links opened per client address (no session needed).
    pub inspects: Window,
    /// New link chats one guest starts (any links); `guest_chats_per_ip` per address as well.
    pub guest_chats: Window,
    pub guest_chats_per_ip: Window,
    /// New link chats one account starts (any links).
    pub account_chats: Window,
    /// New link chats one link owner receives (all senders together).
    pub chats_per_owner: Window,
}
impl Default for ProfileLinkLimits {
    fn default() -> Self {
        Self {
            resets: Window::new(Some(5), Some(20), Some(50)),
            inspects: Window::new(Some(30), Some(300), Some(1000)),
            guest_chats: Window::new(Some(2), Some(5), Some(10)),
            guest_chats_per_ip: Window::new(Some(5), Some(15), Some(40)),
            account_chats: Window::new(Some(3), Some(10), Some(30)),
            chats_per_owner: Window::new(Some(5), Some(20), Some(60)),
        }
    }
}

/// Group invite links: who may join how fast, and how large such a group may get.
///
/// Every group, guests included, holds at most [`Limits::group_members`] (20). Guests stay text-only (no photos, videos or files), joining is
/// rate limited per link, per joiner and per address, a group holds at most
/// `pending_per_group` open join requests, and someone an admin removed cannot come back
/// through the link.
#[derive(Clone, Debug, Deserialize, Serialize, PartialEq, Eq)]
#[serde(default, deny_unknown_fields)]
pub struct GroupLinkLimits {
    /// Links created, reset, changed or revoked per account.
    pub writes: Window,
    /// Link previews opened per client address (no session needed).
    pub inspects: Window,
    /// Join requests through one link (all joiners together).
    pub joins_per_link: Window,
    /// Join requests one guest sends (any links); `guest_joins_per_ip` per address as well.
    pub guest_joins: Window,
    pub guest_joins_per_ip: Window,
    /// Join requests one account sends (any links).
    pub account_joins: Window,
    /// Open join requests one group can hold at a time.
    pub pending_per_group: i64,
    /// Longest expiry an admin can choose, in days (`None` in the request: never expires).
    pub max_days: i64,
    /// Expiry of a new link unless the admin chooses another one.
    pub default_days: i64,
}
impl Default for GroupLinkLimits {
    fn default() -> Self {
        Self {
            writes: Window::new(Some(10), Some(30), Some(100)),
            inspects: Window::new(Some(30), Some(300), Some(1000)),
            joins_per_link: Window::new(Some(20), Some(60), Some(300)),
            guest_joins: Window::new(Some(3), Some(10), Some(20)),
            guest_joins_per_ip: Window::new(Some(10), Some(30), Some(100)),
            account_joins: Window::new(Some(5), Some(20), Some(50)),
            pending_per_group: 25,
            max_days: 30,
            // Owner, 6 Dec 2026: 30 days unless the admin picks another expiry ("never" stays).
            default_days: 30,
        }
    }
}
fn default_message_requests() -> Window {
    Window::new(Some(2), Some(10), Some(20))
}
fn default_like_push_window() -> i64 {
    600
}
fn default_directory() -> Window {
    Window::new(Some(60), Some(600), Some(3000))
}
fn default_notices() -> Window {
    Window::new(Some(2), Some(5), Some(10))
}
fn default_contact_invites() -> Window {
    Window::new(Some(10), Some(60), Some(200))
}
/// Owner proposal, 11 Dec 2026: 100 MB for messages, 1 GB with media, measured on ciphertext.
#[derive(Clone, Debug, Deserialize, Serialize, PartialEq, Eq)]
#[serde(default, deny_unknown_fields)]
pub struct HistoryLimits {
    pub backup_bytes: i64,
    pub backup_media_bytes: i64,
    pub transfer_bytes: i64,
}
impl Default for HistoryLimits {
    fn default() -> Self {
        Self {
            backup_bytes: 100 * 1000 * 1000,
            backup_media_bytes: 1000 * 1000 * 1000,
            transfer_bytes: 1000 * 1000 * 1000,
        }
    }
}
fn default_chat_file_bytes() -> u64 {
    100 * 1024 * 1024
}
fn default_transcripts() -> u32 {
    20_000
}

/// Sticker libraries are end-to-end encrypted owner records (`sticker_pack`, `sticker`) whose
/// artwork is stored as owner-only `sticker` objects. The server counts records and object bytes;
/// the per-pack count lives inside the encrypted records, so clients enforce it (they read it
/// from `/client-config`). Guests have no library on the server and cannot import.
#[derive(Clone, Debug, Deserialize, Serialize, PartialEq, Eq)]
#[serde(default, deny_unknown_fields)]
pub struct StickerLimits {
    /// Stickers in one pack (checked by the clients, which see the pack).
    pub per_pack: u32,
    /// Packs per account (`sticker_pack` records).
    pub packs: u32,
    /// Stickers per account over all packs (`sticker` records).
    pub stickers: u32,
    /// Encrypted bytes of all of an account's sticker objects (artwork, first frames and
    /// converted animations).
    pub storage_bytes: u64,
    /// Largest single sticker object (encrypted).
    pub object_bytes: u64,
    /// Telegram packs looked up (`GET /stickers/telegram/sets/{name}`) per account.
    pub telegram_sets: Window,
    /// Telegram sticker files fetched (`GET /stickers/telegram/files/{id}`) per account; a full
    /// pack is up to two files per sticker (the sticker and its thumbnail).
    pub telegram_files: Window,
}
impl Default for StickerLimits {
    fn default() -> Self {
        Self {
            per_pack: 120,
            packs: 100,
            stickers: 3000,
            storage_bytes: 200 * 1024 * 1024,
            object_bytes: 2 * 1024 * 1024,
            telegram_sets: Window::new(Some(6), Some(30), Some(100)),
            telegram_files: Window::new(Some(300), Some(2000), Some(6000)),
        }
    }
}
#[derive(Clone, Debug, Deserialize, Serialize, PartialEq, Eq)]
#[serde(default, deny_unknown_fields)]
pub struct ContactDiscoveryLimits {
    pub account: Window,
    pub device: Window,
    pub global: Window,
}

impl Default for ContactDiscoveryLimits {
    fn default() -> Self {
        Self {
            account: Window::new(Some(512), Some(2_048), Some(8_192)),
            device: Window::new(Some(256), Some(1_024), Some(4_096)),
            global: Window::new(Some(20_000), None, None),
        }
    }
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
                comments: Window::new(None, None, Some(0)),
                post_edits: Window::new(None, None, Some(0)),
                reports: Window::new(Some(3), Some(10), Some(30)),
                profile_fetches: Window::new(Some(10), Some(100), Some(500)),
                profile_updates: Window::new(Some(5), Some(60), Some(200)),
                interest_checks: Window::new(Some(10), Some(30), Some(100)),
                events: Window::new(None, None, Some(0)),
                projects: Window::new(None, None, Some(0)),
                item_edits: Window::new(None, None, Some(0)),
                rsvps: Window::new(Some(10), Some(60), Some(200)),
                // Only while `group_members_by_plan` is on; refused before that.
                groups: Window::new(Some(2), Some(5), Some(10)),
                group_checks: Window::new(Some(5), Some(20), Some(40)),
                scheduled_posts: Window::new(None, None, Some(0)),
            },
            account: Tier {
                messages: Window::new(Some(60), Some(1500), Some(5000)),
                connection_requests: Window::new(None, None, Some(100)),
                qr_codes: Window::new(Some(20), Some(400), None),
                posts: default_posts(),
                comments: default_comments(),
                post_edits: default_post_edits(),
                reports: default_reports(),
                profile_fetches: default_profile_fetches(),
                profile_updates: default_profile_updates(),
                interest_checks: default_interest_checks(),
                events: default_events(),
                projects: default_projects(),
                item_edits: default_item_edits(),
                rsvps: default_rsvps(),
                groups: default_groups(),
                group_checks: default_group_checks(),
                scheduled_posts: default_scheduled_posts(),
            },
            per_ip: IpTier {
                guest_messages: Window::new(Some(120), Some(1200), Some(5000)),
                guest_connection_requests: Window::new(None, None, Some(1000)),
                guest_registrations: Window::new(None, Some(200), Some(1000)),
                username_checks: Window::new(Some(30), None, None),
                guest_profile_fetches: default_guest_profile_fetches(),
                guest_rsvps: default_rsvps(),
            },
            guest_message_bytes: 16 * 1024,
            account_message_bytes: 256_000,
            peer_card_bytes: 16 * 1024,
            private_profile_bytes: 112 * 1024,
            guest_daily_connections: 20,
            guest_daily_call_minutes: 30,
            group_members: default_group_members(),
            group_members_by_plan: None,
            chat_files_by_plan: None,
            scheduled_waiting: default_scheduled_waiting(),
            message_requests_need_plan: true,
            community_members: default_community_members(),
            quotas: Quotas::default(),
            promo: Promo::default(),
            stickers: StickerLimits::default(),
            chat_file_bytes: default_chat_file_bytes(),
            transcripts: default_transcripts(),
            history: HistoryLimits::default(),
            calls: crate::calls::CallLimits::default(),
            contact_discovery: ContactDiscoveryLimits::default(),
            contact_invites: default_contact_invites(),
            profile_links: ProfileLinkLimits::default(),
            message_requests: default_message_requests(),
            directory: default_directory(),
            notices: default_notices(),
            group_links: GroupLinkLimits::default(),
            like_push_window_seconds: default_like_push_window(),
            event_guard: Default::default(),
            signups_per_ip: default_signups_per_ip(),
            guest_pow: PowSpike::default(),
            lookups: LookupLimits::default(),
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
        // A message with ten photos carries their keys and blurred previews; the server can't see
        // which message has files, so guests who may send them get the accounts' size.
        if actor.anonymous() && self.chat_files_by_plan.is_none() {
            self.guest_message_bytes
        } else {
            self.account_message_bytes
        }
    }
}

/// A subscription tier (docs/specs/subscriptions.md, owner decisions 14 Dec 2026). Free accounts
/// chat, read and join; publishing posts, creating events and projects and hosting communities
/// need Plus or higher (`Plan::publishes`). Guests cannot post at all.
#[derive(Clone, Copy, Debug, Deserialize, Serialize, PartialEq, Eq, PartialOrd, Ord)]
#[serde(rename_all = "lowercase")]
pub enum Plan {
    Free,
    Plus,
    Pro,
    Max,
}
impl Plan {
    /// The `accounts.plan` column. `basic` (development fixtures) is an alias of Plus and
    /// `creator` of Pro; anything unknown is Free.
    pub fn from_column(value: &str) -> Self {
        match value {
            "plus" | "basic" => Self::Plus,
            "pro" | "creator" => Self::Pro,
            "max" => Self::Max,
            _ => Self::Free,
        }
    }
    /// Whether the plan may publish root posts, create events and projects and host communities.
    pub fn publishes(self) -> bool {
        self != Self::Free
    }
    pub fn name(self) -> &'static str {
        match self {
            Self::Free => "free",
            Self::Plus => "plus",
            Self::Pro => "pro",
            Self::Max => "max",
        }
    }
}

/// A monthly (calendar month, UTC) and a daily (UTC day) cap; `None` means no cap.
#[derive(Clone, Copy, Debug, Default, Deserialize, Serialize, PartialEq, Eq)]
#[serde(deny_unknown_fields)]
pub struct Allowance {
    pub month: Option<u64>,
    pub day: Option<u64>,
}
const fn per(month: u64, day: Option<u64>) -> Allowance {
    Allowance {
        month: Some(month),
        day,
    }
}

/// What one plan allows.
#[derive(Clone, Copy, Debug, Deserialize, Serialize, PartialEq, Eq)]
#[serde(deny_unknown_fields)]
pub struct PlanQuota {
    /// New root posts (kind `post`), public and private together; one post counts once whatever
    /// its photos (owner decisions, 23 Dec 2026). Replies and chat messages do not count here.
    #[serde(default)]
    pub posts: Allowance,
    /// Public replies (comments). The wire name stays `public_posts`.
    pub public_posts: Allowance,
    /// Public media units: a photo is `photo_units`, a video `video_units`.
    pub public_media: Allowance,
    /// Replies (comments) to Met or Close-friends posts. The wire name stays `private_posts`.
    pub private_posts: Allowance,
    /// Photos and videos in Met and Close-friends posts, one per item (videos have no separate
    /// limit; owner decisions, 23 Dec 2026).
    pub private_media: Allowance,
    /// Encrypted bytes uploaded (`POST /media`, chat attachments), every purpose.
    pub upload_bytes: Allowance,
    /// Public profile image and background checks (`POST /images/check`: the known-CSAM hash
    /// lookup only; no image goes to an outside service).
    #[serde(default)]
    pub profile_checks: Allowance,
    /// Everything the account stores at once (media objects that have not expired: post media,
    /// profile images, chat attachments); `None` means no cap. Not a period quota.
    #[serde(default)]
    pub storage_bytes: Option<u64>,
    /// How far ahead an event may start, in days; `None` keeps the global limit.
    #[serde(default)]
    pub event_days: Option<u64>,
}
pub const GIB: u64 = 1024 * 1024 * 1024;
impl PlanQuota {
    pub fn get(&self, metric: Metric) -> Allowance {
        match metric {
            Metric::Posts => self.posts,
            Metric::PublicPosts => self.public_posts,
            Metric::PublicMedia => self.public_media,
            Metric::PrivatePosts => self.private_posts,
            Metric::PrivateMedia => self.private_media,
            Metric::UploadBytes => self.upload_bytes,
            Metric::ProfileChecks => self.profile_checks,
        }
    }
}

/// One counted quota.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Metric {
    /// New root posts, any audience.
    Posts,
    /// Public replies.
    PublicPosts,
    PublicMedia,
    /// Met and Close-friends replies.
    PrivatePosts,
    PrivateMedia,
    UploadBytes,
    ProfileChecks,
}
impl Metric {
    pub const ALL: [Metric; 7] = [
        Self::Posts,
        Self::PublicPosts,
        Self::PublicMedia,
        Self::PrivatePosts,
        Self::PrivateMedia,
        Self::UploadBytes,
        Self::ProfileChecks,
    ];
    pub fn name(self) -> &'static str {
        match self {
            Self::Posts => "posts",
            Self::PublicPosts => "public_posts",
            Self::PublicMedia => "public_media",
            Self::PrivatePosts => "private_posts",
            Self::PrivateMedia => "private_media",
            Self::UploadBytes => "upload_bytes",
            Self::ProfileChecks => "profile_checks",
        }
    }
    /// The 429 error code when this quota is used up.
    pub fn code(self) -> &'static str {
        match self {
            Self::Posts => "quota_posts",
            Self::PublicPosts => "quota_public_posts",
            Self::PublicMedia => "quota_public_media",
            Self::PrivatePosts => "quota_private_posts",
            Self::PrivateMedia => "quota_private_media",
            Self::UploadBytes => "quota_upload_bytes",
            Self::ProfileChecks => "quota_profile_checks",
        }
    }
}

/// Posting quotas per plan. Usage is always counted; `enabled: false` stops enforcing it
/// (bulk tests and seeded test stacks).
#[derive(Clone, Debug, Serialize, PartialEq, Eq)]
pub struct Quotas {
    pub enabled: bool,
    pub photo_units: u64,
    pub video_units: u64,
    pub free: PlanQuota,
    pub plus: PlanQuota,
    pub pro: PlanQuota,
    pub max: PlanQuota,
}
/// One plan's numbers in table order: new posts per day, public replies (month, day), public
/// media units (month, day), Met + close replies per month, private media items (month, day), GiB
/// uploaded per month, GiB stored, event planning days.
#[allow(clippy::too_many_arguments)]
fn plan_quota(
    posts_day: Option<u64>,
    replies: (u64, u64),
    media: (u64, u64),
    private: u64,
    items: (u64, u64),
    gib: u64,
    stored_gib: u64,
    event_days: u64,
) -> PlanQuota {
    PlanQuota {
        profile_checks: per(4, Some(2)),
        storage_bytes: Some(stored_gib * GIB),
        event_days: Some(event_days),
        posts: Allowance {
            month: None,
            day: posts_day,
        },
        public_posts: per(replies.0, Some(replies.1)),
        public_media: per(media.0, Some(media.1)),
        private_posts: per(private, None),
        private_media: per(items.0, Some(items.1)),
        upload_bytes: per(gib * GIB, None),
    }
}
impl Default for Quotas {
    /// The tier table of docs/specs/subscriptions.md (owner decisions, 23 Dec 2026): variable
    /// costs at full use stay at or below 57 % of each paid plan's net revenue
    /// (`tests::costs_stay_within_57_percent_of_net_revenue`). Free publishes nothing
    /// (`Plan::publishes`) and keeps its reply limits; a public video is 5 photo units, private
    /// videos only count as private media.
    fn default() -> Self {
        Self {
            enabled: true,
            photo_units: 1,
            video_units: 5,
            free: plan_quota(None, (100, 10), (0, 0), 300, (0, 0), 1, 2, 0),
            plus: plan_quota(Some(10), (400, 15), (45, 15), 1000, (600, 60), 3, 10, 92),
            pro: plan_quota(Some(15), (750, 25), (75, 25), 3000, (2000, 150), 6, 20, 366),
            max: plan_quota(
                Some(20),
                (1000, 40),
                (160, 50),
                6000,
                (5000, 300),
                15,
                40,
                366,
            ),
        }
    }
}
impl Quotas {
    pub fn plan(&self, plan: Plan) -> &PlanQuota {
        match plan {
            Plan::Free => &self.free,
            Plan::Plus => &self.plus,
            Plan::Pro => &self.pro,
            Plan::Max => &self.max,
        }
    }
}
/// Objects merge key by key onto the defaults, so `{"free":{"public_posts":{"day":3}}}` changes
/// one number; any other value (including `null`, meaning no cap) replaces.
fn merge(base: &mut serde_json::Value, overlay: serde_json::Value) {
    match (base, overlay) {
        (serde_json::Value::Object(b), serde_json::Value::Object(o)) => {
            for (k, v) in o {
                match b.get_mut(&k) {
                    Some(slot) => merge(slot, v),
                    None => {
                        b.insert(k, v);
                    }
                }
            }
        }
        (slot, v) => *slot = v,
    }
}
impl<'de> Deserialize<'de> for Quotas {
    fn deserialize<D: serde::Deserializer<'de>>(d: D) -> std::result::Result<Self, D::Error> {
        #[derive(Deserialize)]
        #[serde(deny_unknown_fields)]
        struct Raw {
            enabled: bool,
            photo_units: u64,
            video_units: u64,
            free: PlanQuota,
            plus: PlanQuota,
            pro: PlanQuota,
            max: PlanQuota,
        }
        use serde::de::Error;
        let overlay = serde_json::Value::deserialize(d)?;
        let mut base = serde_json::to_value(Quotas::default()).map_err(D::Error::custom)?;
        merge(&mut base, overlay);
        // The separate video allowances were dropped (owner decisions, 23 Dec 2026); an older
        // configuration that still sets them keeps starting and the numbers are ignored.
        for plan in ["free", "plus", "pro", "max"] {
            if let Some(o) = base
                .get_mut(plan)
                .and_then(serde_json::Value::as_object_mut)
            {
                o.remove("videos");
                o.remove("video_minutes");
            }
        }
        let r: Raw = serde_json::from_value(base).map_err(D::Error::custom)?;
        Ok(Self {
            enabled: r.enabled,
            photo_units: r.photo_units,
            video_units: r.video_units,
            free: r.free,
            plus: r.plus,
            pro: r.pro,
            max: r.max,
        })
    }
}

/// The launch promo (owner decision 28 Nov 2026): the first `slots` email-verified signups get
/// `plan` for `days` from verification, then fall back to their own plan (Free).
#[derive(Clone, Debug, Deserialize, Serialize, PartialEq, Eq)]
#[serde(default, deny_unknown_fields)]
pub struct Promo {
    pub slots: u32,
    pub days: u32,
    pub plan: Plan,
}
impl Default for Promo {
    fn default() -> Self {
        Self {
            slots: 100,
            days: 30,
            plan: Plan::Plus,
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

fn keys_of(s: &AppState, subjects: &[Subject<'_>], now: u64) -> Vec<(String, u32, u64)> {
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
    keys
}

/// Count the keys in Dragonfly. `None` when Dragonfly failed or was too slow; otherwise the
/// retry time of the longest exceeded window (nothing counted then), if any.
async fn remote(s: &AppState, keys: &[(String, u32, u64)]) -> Option<Option<u64>> {
    let outcome = tokio::time::timeout(std::time::Duration::from_millis(600), async {
        let mut c = s.cache.get_multiplexed_async_connection().await?;
        let mut pipe = redis::pipe();
        pipe.atomic();
        for (key, _, reset) in keys {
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
            for (key, _, _) in keys {
                undo.decr(key, 1).ignore();
            }
            let () = undo.query_async(&mut c).await?;
        }
        Ok::<_, redis::RedisError>(exceeded)
    })
    .await;
    match outcome {
        Ok(Ok(exceeded)) => Some(exceeded),
        _ => None,
    }
}

/// Count one event for every subject. If any window is over its limit, the event is not counted
/// anywhere and the request fails with 429 `code` and `Retry-After` (seconds until the longest
/// exceeded window resets). Fails open when Dragonfly can't answer.
pub async fn check(s: &AppState, subjects: &[Subject<'_>], code: &'static str) -> Result<()> {
    let keys = keys_of(s, subjects, now());
    if keys.is_empty() {
        return Ok(());
    }
    if let Some(Some(retry)) = remote(s, &keys).await {
        return Err(ApiError::new(429, code).retry_after(retry));
    }
    Ok(())
}

/// [`check`] for the abuse-prone actions (signup, guest registration, reports, message
/// requests): when Dragonfly errors or times out, this server's in-process [`Fallback`] counts
/// the same windows instead of letting everything through.
pub async fn check_strict(
    s: &AppState,
    subjects: &[Subject<'_>],
    code: &'static str,
) -> Result<()> {
    let now = now();
    let keys = keys_of(s, subjects, now);
    if keys.is_empty() {
        return Ok(());
    }
    let exceeded = match remote(s, &keys).await {
        Some(exceeded) => exceeded,
        None => s.local.fallback.count(&keys, now),
    };
    match exceeded {
        Some(retry) => Err(ApiError::new(429, code).retry_after(retry)),
        None => Ok(()),
    }
}

/// Charge a whole discovery batch to the authenticated account and device plus the shared
/// service quota. Redis sees counts and scope identifiers. It receives no lookup inputs.
/// Fail closed on a cache outage so parallel instances cannot exceed the global budget.
pub async fn check_contact_discovery(
    s: &AppState,
    account_id: &str,
    device_id: &str,
    units: u32,
) -> Result<()> {
    if !(1..=64).contains(&units) {
        return Err(ApiError::invalid("invalid_discovery_batch"));
    }
    let quota = &s.settings.limits.contact_discovery;
    let device = format!("{account_id}:{device_id}");
    let keys = keys_of(
        s,
        &[
            Subject {
                scope: "contact-discovery-account",
                who: account_id,
                window: &quota.account,
            },
            Subject {
                scope: "contact-discovery-device",
                who: &device,
                window: &quota.device,
            },
            Subject {
                scope: "contact-discovery-global",
                who: "all",
                window: &quota.global,
            },
        ],
        now(),
    );
    charge_discovery(s, &keys, units).await
}

/// Bound anonymous work before doing any permit cryptography. Window-specific keys prevent
/// the counters from becoming cross-window address identifiers.
pub(crate) async fn check_discovery_ingress(s: &AppState, ip: &ClientIp) -> Result<()> {
    let now = now();
    let who = crate::security::keyed(
        "contact-discovery-ingress",
        &format!("{}:{}", now / MINUTE, ip.0),
    );
    let keys = keys_of(
        s,
        &[
            Subject {
                scope: "contact-discovery-ingress-source",
                who: &who,
                window: &Window::new(Some(256), None, None),
            },
            Subject {
                scope: "contact-discovery-ingress-global",
                who: "all",
                window: &Window::new(Some(20_000), None, None),
            },
        ],
        now,
    );
    charge_discovery(s, &keys, 1).await
}

async fn charge_discovery(s: &AppState, keys: &[(String, u32, u64)], units: u32) -> Result<()> {
    if keys.is_empty() {
        return Ok(());
    }

    let script = redis::Script::new(
        r#"
        local units = tonumber(ARGV[1])
        local retry = 0
        for i, key in ipairs(KEYS) do
            local used = tonumber(redis.call('GET', key) or '0')
            if used + units > tonumber(ARGV[i * 2]) then
                retry = math.max(retry, tonumber(ARGV[i * 2 + 1]))
            end
        end
        if retry > 0 then return retry end
        for i, key in ipairs(KEYS) do
            redis.call('INCRBY', key, units)
            redis.call('EXPIRE', key, tonumber(ARGV[i * 2 + 1]) + 5)
        end
        return 0
    "#,
    );
    let mut invocation = script.prepare_invoke();
    invocation.arg(units);
    for (key, limit, reset) in keys {
        invocation.key(key).arg(limit).arg(reset);
    }
    let retry: u64 = tokio::time::timeout(std::time::Duration::from_millis(600), async {
        let mut connection = s.cache.get_multiplexed_async_connection().await?;
        invocation.invoke_async(&mut connection).await
    })
    .await
    .ok()
    .and_then(std::result::Result::ok)
    .ok_or_else(|| ApiError::new(503, "contact_discovery_unavailable"))?;
    if retry > 0 {
        return Err(ApiError::new(429, "contact_discovery_rate_limited").retry_after(retry));
    }
    Ok(())
}

/// Most keys the fallback counter holds. When it is full of live windows (a cache outage under
/// heavy load), it refuses new subjects rather than growing or forgetting limits.
pub const FALLBACK_KEYS: usize = 50_000;

/// The in-process fixed-window counter used while Dragonfly is unavailable. Per server process,
/// bounded in size; a key is forgotten when its window ends.
#[derive(Default)]
pub struct Fallback {
    counts: std::sync::Mutex<std::collections::HashMap<String, (u32, u64)>>,
}
impl Fallback {
    /// Count one event for every key (`(key, limit, seconds left in its window)`); like
    /// Dragonfly, nothing is counted when a window is over its limit. Returns the retry time.
    pub fn count(&self, keys: &[(String, u32, u64)], now: u64) -> Option<u64> {
        let mut counts = self.counts.lock().unwrap_or_else(|e| e.into_inner());
        let new = |c: &std::collections::HashMap<String, (u32, u64)>| {
            keys.iter().filter(|(k, _, _)| !c.contains_key(k)).count()
        };
        if counts.len() + new(&counts) > FALLBACK_KEYS {
            counts.retain(|_, (_, until)| *until > now);
        }
        if counts.len() + new(&counts) > FALLBACK_KEYS {
            return keys.iter().map(|(_, _, reset)| *reset).max();
        }
        let current = |c: &std::collections::HashMap<String, (u32, u64)>, key: &str| {
            c.get(key)
                .filter(|(_, until)| *until > now)
                .map(|(n, _)| *n)
                .unwrap_or(0)
        };
        let exceeded = keys
            .iter()
            .filter(|(key, limit, _)| current(&counts, key) + 1 > *limit)
            .map(|(_, _, reset)| *reset)
            .max();
        if exceeded.is_none() {
            for (key, _, reset) in keys {
                let n = current(&counts, key) + 1;
                counts.insert(key.clone(), (n, now + reset));
            }
        }
        exceeded
    }
    pub fn len(&self) -> usize {
        self.counts.lock().map(|c| c.len()).unwrap_or(0)
    }
    pub fn is_empty(&self) -> bool {
        self.len() == 0
    }
}

/// The current guest proof-of-work level (see [`PowSpike`]).
#[derive(Debug, Default, Clone, PartialEq, Eq)]
pub struct PowState {
    minute: u64,
    count: u32,
    extra: u8,
    changed_minute: u64,
    last_spike: Option<u64>,
}
impl PowState {
    /// Count one registration challenge in `minute` and return the bits to ask for.
    pub fn next(&mut self, base: u8, spike: &PowSpike, minute: u64) -> u8 {
        if minute != self.minute {
            self.minute = minute;
            self.count = 0;
        }
        self.count = self.count.saturating_add(1);
        let ceiling = spike.max_bits.min(24).max(base);
        if self.count > spike.per_minute {
            self.last_spike = Some(minute);
            if self.changed_minute != minute && base + self.extra < ceiling {
                self.extra = (self.extra + spike.step_bits).min(ceiling - base);
                self.changed_minute = minute;
            }
        } else if self.extra > 0
            && self.changed_minute != minute
            && self
                .last_spike
                .is_none_or(|m| minute >= m + spike.calm_minutes)
        {
            self.extra = self.extra.saturating_sub(spike.step_bits.max(1));
            self.changed_minute = minute;
        }
        (base + self.extra).min(ceiling)
    }
    /// Extra bits above the configured base right now.
    pub fn extra(&self) -> u8 {
        self.extra
    }
}

/// In-process state of one server (`AppState::local`).
#[derive(Default)]
pub struct Local {
    pub fallback: Fallback,
    pub pow: std::sync::Mutex<PowState>,
}

/// The proof-of-work bits for the next guest registration challenge (counts the challenge).
pub fn guest_pow_bits(s: &AppState) -> u8 {
    let mut pow = s.local.pow.lock().unwrap_or_else(|e| e.into_inner());
    pow.next(
        s.settings.anonymous_pow_bits,
        &s.settings.limits.guest_pow,
        now() / MINUTE,
    )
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

/// [`check_actor`] with the in-process fallback of [`check_strict`].
pub async fn check_actor_strict(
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
    check_strict(s, &subjects, code).await
}

/// The client address as seen by the outermost trusted proxy.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ClientIp(pub String);
impl ClientIp {
    /// The counter key for this address: a hash, so raw addresses are not stored.
    pub fn key(&self) -> String {
        crate::security::keyed("client-ip", &self.0)[..32].to_owned()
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
    fn quota_overrides_keep_the_other_numbers() {
        let l: Limits = serde_json::from_value(serde_json::json!({
            "quotas": {"free": {"public_posts": {"day": 3}, "upload_bytes": {"month": null}}, "video_units": 3},
            "promo": {"slots": 2}
        }))
        .unwrap();
        let d = Quotas::default();
        assert_eq!(l.quotas.free.public_posts, per(100, Some(3)));
        assert_eq!(l.quotas.free.upload_bytes, Allowance::default());
        assert_eq!(l.quotas.free.public_media, d.free.public_media);
        assert_eq!(l.quotas.plus, d.plus);
        assert_eq!(l.quotas.video_units, 3);
        // Older configurations with the dropped video allowances still load.
        let old: Limits = serde_json::from_value(serde_json::json!({
            "quotas": {"plus": {"videos": {"month": 3, "day": 1}, "video_minutes": {"month": 9}}}
        }))
        .unwrap();
        assert_eq!(old.quotas.plus, d.plus);
        assert_eq!(
            l.promo,
            Promo {
                slots: 2,
                ..Promo::default()
            }
        );
        assert!(
            serde_json::from_value::<Limits>(serde_json::json!({"quotas": {"gold": {}}})).is_err()
        );
        assert!(serde_json::from_value::<Limits>(
            serde_json::json!({"quotas": {"free": {"public_posts": {"week": 1}}}})
        )
        .is_err());
    }

    #[test]
    fn tiers_follow_the_owners_table_and_grow() {
        let q = Quotas::default();
        let day = |d: u64| Allowance {
            month: None,
            day: Some(d),
        };
        // Free: replies only, with its earlier reply limits.
        assert_eq!(q.free.posts, Allowance::default());
        assert_eq!(q.free.public_posts, per(100, Some(10)));
        assert_eq!(q.free.private_posts, per(300, None));
        assert_eq!(q.free.public_media, per(0, Some(0)));
        assert_eq!(q.free.private_media, per(0, Some(0)));
        assert_eq!(q.free.upload_bytes, per(GIB, None));
        assert_eq!(q.free.storage_bytes, Some(2 * GIB));
        // Owner decisions, 23 Dec 2026.
        assert_eq!(
            (q.plus.posts, q.pro.posts, q.max.posts),
            (day(10), day(15), day(20))
        );
        assert_eq!(q.plus.public_media, per(45, Some(15)));
        assert_eq!(q.pro.public_media, per(75, Some(25)));
        assert_eq!(q.max.public_media, per(160, Some(50)));
        assert_eq!(q.plus.public_posts, per(400, Some(15)));
        assert_eq!(q.pro.public_posts, per(750, Some(25)));
        assert_eq!(q.max.public_posts, per(1000, Some(40)));
        assert_eq!(q.plus.private_posts, per(1000, None));
        assert_eq!(q.max.private_posts, per(6000, None));
        assert_eq!(q.plus.private_media, per(600, Some(60)));
        assert_eq!(q.pro.private_media, per(2000, Some(150)));
        assert_eq!(q.max.private_media, per(5000, Some(300)));
        assert_eq!(q.plus.upload_bytes, per(3 * GIB, None));
        assert_eq!(q.plus.event_days, Some(92));
        assert_eq!(q.max.storage_bytes, Some(40 * GIB));
        assert_eq!(q.max.event_days, Some(366));
        assert_eq!((q.photo_units, q.video_units), (1, 5));
        assert!(!Plan::Free.publishes() && Plan::Plus.publishes());
        let tiers = [q.free, q.plus, q.pro, q.max];
        for pair in tiers.windows(2) {
            for m in Metric::ALL {
                let (lower, higher) = (pair[0].get(m), pair[1].get(m));
                match m {
                    Metric::ProfileChecks => assert_eq!(lower, higher),
                    // New posts have a daily cap only.
                    Metric::Posts => assert!(lower.day.unwrap_or(0) < higher.day.unwrap(), "posts"),
                    _ => assert!(lower.month < higher.month, "{}", m.name()),
                }
            }
            assert!(pair[0].storage_bytes < pair[1].storage_bytes);
        }
        assert_eq!(Plan::from_column("basic"), Plan::Plus);
        assert_eq!(Plan::from_column("creator"), Plan::Pro);
        assert_eq!(Plan::from_column("free"), Plan::Free);
        assert_eq!(Plan::from_column("max"), Plan::Max);
        // The daily post and reply caps stay inside the short-window abuse limits.
        let account = Limits::default().account;
        assert!(q.max.posts.day.unwrap() <= account.posts.day.unwrap() as u64);
        assert!(q.max.public_posts.day.unwrap() <= account.comments.day.unwrap() as u64);
    }

    /// docs/specs/subscriptions.md section 2: what a paid plan costs us at full use stays at or
    /// below 57 % of its net revenue on every channel (owner decisions, 23 Dec 2026). The unit
    /// costs are the spec's; the 26 % App Store commission before the Small Business Program is
    /// confirmed is a known, documented exception and not checked here.
    #[test]
    fn costs_stay_within_57_percent_of_net_revenue() {
        let q = Quotas::default();
        const PHOTO: f64 = 0.0144; // € per public photo check
        const VIDEO: f64 = 0.066; // € per public video check
        const TEXT: f64 = 0.0001; // € per public text check
        const PROFILE: f64 = 0.016; // € per profile image check
        const STORED_GB: f64 = 0.013; // € per GB stored a month
        const SERVED_GB: f64 = 0.001; // € per GB served; uploads are served about 10 times
        const GATHERINGS: f64 = 600.0; // public events and projects a month (anti-spam cap)
        let gb = |bytes: u64| bytes as f64 / GIB as f64;
        let cost = |p: &PlanQuota| {
            let units = p.public_media.month.unwrap() as f64;
            // The worse of all photos or all videos for the same units.
            let media =
                (units / q.photo_units as f64 * PHOTO).max(units / q.video_units as f64 * VIDEO);
            let posts = 31.0 * p.posts.day.unwrap() as f64;
            let text = TEXT * (posts + p.public_posts.month.unwrap() as f64 + GATHERINGS);
            let checks = p.profile_checks.month.unwrap() as f64 * PROFILE;
            let storage = gb(p.storage_bytes.unwrap()) * STORED_GB;
            let served = gb(p.upload_bytes.month.unwrap()) * 10.0 * SERVED_GB;
            media + text + checks + storage + served
        };
        let web_month = |g: f64| g / 1.19 - g * (0.035 + 0.015 + 0.007) - 0.25;
        let web_year = |y: f64| (y / 1.19 - y * 0.057 - 0.25) / 12.0;
        let app_month = |g: f64| g / 1.19 * 0.85;
        let app_year = |y: f64| y / 1.19 * 0.85 / 12.0;
        for (plan, web, app, expected) in [
            (&q.plus, (3.0, 30.0), (2.99, 29.99), 1.00),
            (&q.pro, (5.0, 50.0), (4.99, 49.99), 1.65),
            (&q.max, (10.0, 100.0), (9.99, 99.99), 3.26),
        ] {
            let c = cost(plan);
            assert!(
                (c - expected).abs() < 0.01,
                "cost {c:.4} (spec table: {expected})"
            );
            for net in [
                web_month(web.0),
                web_year(web.1),
                app_month(app.0),
                app_year(app.1),
            ] {
                assert!(
                    c / net <= 0.57,
                    "cost {c:.2} is {:.1} % of {net:.2}",
                    c / net * 100.0
                );
            }
        }
    }

    #[test]
    fn comments_and_edits_have_sensible_limits() {
        let l = Limits::default();
        for w in [l.account.comments, l.account.post_edits] {
            let (m, h, d) = (w.minute.unwrap(), w.hour.unwrap(), w.day.unwrap());
            assert!(m >= 3 && m < h && h < d, "{w:?}");
        }
        // Guests cannot comment or edit; a public edit costs a check, so fewer edits than posts.
        assert_eq!(l.guest.comments.day, Some(0));
        assert_eq!(l.guest.post_edits.day, Some(0));
        assert!(l.account.post_edits.day < l.account.posts.day);
        // Partial overrides keep the other windows.
        let o: Limits =
            serde_json::from_value(serde_json::json!({"account":{"messages":{},"connection_requests":{},"qr_codes":{},"comments":{"minute":2}}}))
                .unwrap();
        assert_eq!(o.account.comments.minute, Some(2));
        assert_eq!(o.account.post_edits, default_post_edits());
    }

    #[test]
    fn the_fallback_counts_windows_and_stays_bounded() {
        let f = Fallback::default();
        let keys = vec![("a".to_owned(), 2, 60), ("b".to_owned(), 5, 3600)];
        assert_eq!(f.count(&keys, 1000), None);
        assert_eq!(f.count(&keys, 1001), None);
        // Over the minute window: refused with the longest exceeded window, nothing counted.
        assert_eq!(f.count(&keys, 1002), Some(60));
        assert_eq!(f.count(&keys[1..], 1003), None);
        // The minute window ended: allowed again.
        assert_eq!(f.count(&keys, 1061), None);
        // Full of live windows: new subjects are refused instead of growing the map.
        let big = Fallback::default();
        for i in 0..FALLBACK_KEYS {
            assert_eq!(big.count(&[(i.to_string(), 1, 60)], 0), None);
        }
        assert_eq!(big.count(&[("new".into(), 1, 60)], 1), Some(60));
        assert_eq!(big.len(), FALLBACK_KEYS);
        // Once those windows end, old keys are dropped and new ones counted.
        assert_eq!(big.count(&[("new".into(), 1, 60)], 61), None);
        assert_eq!(big.len(), 1);
    }

    #[test]
    fn guest_pow_rises_during_a_spike_and_falls_back() {
        let spike = PowSpike {
            per_minute: 3,
            step_bits: 2,
            max_bits: 22,
            calm_minutes: 2,
        };
        let mut p = PowState::default();
        let bits: Vec<u8> = (0..5).map(|_| p.next(18, &spike, 100)).collect();
        assert_eq!(bits, vec![18, 18, 18, 20, 20], "one step per minute");
        let bits: Vec<u8> = (0..5).map(|_| p.next(18, &spike, 101)).collect();
        assert_eq!(bits, vec![20, 20, 20, 22, 22]);
        // Never beyond the ceiling.
        let bits: Vec<u8> = (0..5).map(|_| p.next(18, &spike, 102)).collect();
        assert_eq!(*bits.last().unwrap(), 22);
        // Calm: stays up for `calm_minutes`, then one step a minute back to the base.
        assert_eq!(p.next(18, &spike, 103), 22);
        assert_eq!(p.next(18, &spike, 104), 20);
        assert_eq!(p.next(18, &spike, 104), 20);
        assert_eq!(p.next(18, &spike, 105), 18);
        assert_eq!(p.next(18, &spike, 106), 18);
        // A base above the configured maximum is never lowered.
        let mut q = PowState::default();
        for _ in 0..10 {
            assert_eq!(q.next(24, &spike, 1), 24);
        }
    }

    /// The live server got these numbers through `SOCIALHUB_LIMITS` before a release carried them
    /// (27 Dec 2026). `per_ip` has to be complete there; everything else keeps its default.
    #[test]
    fn a_full_room_behind_one_address_can_sign_up() {
        let l = Limits::default();
        assert_eq!(
            l.per_ip.guest_registrations,
            Window::new(None, Some(200), Some(1000))
        );
        assert_eq!(
            l.signups_per_ip,
            Window::new(Some(20), Some(100), Some(300))
        );
        assert_eq!(
            l.per_ip.guest_connection_requests,
            Window::new(None, None, Some(1000))
        );
        let live: Limits = serde_json::from_str(LIVE_OVERRIDE).unwrap();
        assert_eq!(live, l);
        assert!(serde_json::from_str::<Limits>(
            r#"{"per_ip":{"guest_registrations":{"hour":200,"day":1000}}}"#
        )
        .is_err());
    }
    const LIVE_OVERRIDE: &str = r#"{"per_ip":{"guest_messages":{"minute":120,"hour":1200,"day":5000},"guest_connection_requests":{"day":1000},"guest_registrations":{"hour":200,"day":1000},"username_checks":{"minute":30},"guest_profile_fetches":{"minute":60,"hour":600,"day":3000}},"signups_per_ip":{"minute":20,"hour":100,"day":300}}"#;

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
            (l.guest.interest_checks, l.account.interest_checks),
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
