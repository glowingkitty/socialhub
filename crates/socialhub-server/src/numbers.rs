//! The operator's numbers and warnings (docs/specs/guest-limit-and-numbers.md).
//!
//! Once a day (Europe/Berlin) the worker adds up what is on the server and keeps the totals of
//! that day: no ids, no names, no lists, no places. Nothing new is stored per person for it;
//! "active" comes from the last-seen times that exist anyway, and the spec says what those can't
//! show. Warnings go out by email and Discord, at most once per cause, day and channel.
use crate::{
    error::{ApiError, Result},
    guest_limit,
    state::AppState,
};
use chrono::{DateTime, Datelike, NaiveDate, Timelike, Utc};
use serde::{Deserialize, Serialize};
use serde_json::{json, Map, Value};
use sqlx::Row;
use std::sync::atomic::{AtomicI64, Ordering};

const GIB: f64 = 1_073_741_824.0;
/// Looked at this often (the worker's loop runs every few seconds).
const TICK_SECONDS: i64 = 60;
const RETRY_MINUTES: i32 = 10;
const MAX_ATTEMPTS: i32 = 5;
/// When the daily Discord message and the Monday email go out (Berlin time).
const DAILY_HOUR: u32 = 9;
const WEEKLY_HOUR: u32 = 7;
/// Counting after this hour no longer shows the evening before exactly.
const LATE_HOUR: u32 = 3;

/// What things cost (docs/specs/subscriptions.md, docs/runbooks/hetzner-migration.md), and when
/// to warn. `SOCIALHUB_NUMBERS` (JSON) overrides single values. Without VAT.
#[derive(Clone, Debug, Deserialize, Serialize)]
#[serde(default, deny_unknown_fields)]
pub struct NumbersSettings {
    /// Send the daily Discord message and the weekly email.
    pub reports: bool,
    /// Cents a month: the VM with IPv4 and backups, and the object storage base fee (invoiced).
    pub server_cents: f64,
    pub storage_base_cents: f64,
    /// Included in the base fee; above it, cents per TiB and month.
    pub storage_included_gib: f64,
    pub storage_cents_per_tib: f64,
    /// Everything stored is stored again in the backup (assumed).
    pub storage_copies: f64,
    /// Cents per checked public photo and video (assumed from list prices and typical sizes).
    pub photo_cents: f64,
    pub video_cents: f64,
    /// Payment fees: a web payment's share and fixed cents; Apple's share (assumed).
    pub web_fee: f64,
    pub web_fee_cents: f64,
    pub apple_fee: f64,
    /// VAT inside the gross price (assumed: Germany for everyone).
    pub vat: f64,
    /// Warn about new guests from this many in an hour, if it is also `spike_factor` times usual.
    pub spike_min: i64,
    pub spike_factor: f64,
    /// Warn when a week's growth is at least this much and far above the growth in people.
    pub storage_growth_gib: f64,
    pub cost_growth_cents: f64,
}
impl Default for NumbersSettings {
    fn default() -> Self {
        Self {
            reports: false,
            server_cents: 709.0,
            storage_base_cents: 649.0,
            storage_included_gib: 1024.0,
            storage_cents_per_tib: 647.0,
            storage_copies: 2.0,
            photo_cents: 1.44,
            video_cents: 6.6,
            web_fee: 0.057,
            web_fee_cents: 25.0,
            apple_fee: 0.15,
            vat: 0.19,
            spike_min: 20,
            spike_factor: 5.0,
            storage_growth_gib: 1.0,
            cost_growth_cents: 500.0,
        }
    }
}

// ---- time ---------------------------------------------------------------------------------

/// Berlin's date and hour; PostgreSQL knows the time zone rules.
async fn berlin(s: &AppState, now: DateTime<Utc>) -> Result<(NaiveDate, u32)> {
    let local: chrono::NaiveDateTime = sqlx::query_scalar("SELECT $1 AT TIME ZONE 'Europe/Berlin'")
        .bind(now)
        .fetch_one(&s.pool)
        .await?;
    Ok((local.date(), local.hour()))
}

// ---- counters -----------------------------------------------------------------------------

/// Add to one of today's sums. Never fails the caller.
pub async fn add(s: &AppState, name: &'static str, n: i64) {
    if n <= 0 {
        return;
    }
    if let Err(e) = sqlx::query(
        "INSERT INTO daily_counters(day,name,count) VALUES(($1 AT TIME ZONE 'Europe/Berlin')::date,$2,$3)
         ON CONFLICT (day,name) DO UPDATE SET count=daily_counters.count+excluded.count",
    )
    .bind(s.now())
    .bind(name)
    .bind(n)
    .execute(&s.pool)
    .await
    {
        eprintln!("daily counter {name}: {e}");
    }
}

// ---- collecting ---------------------------------------------------------------------------

const PEOPLE: &str = "
WITH span AS (SELECT $1::date::timestamp AT TIME ZONE 'Europe/Berlin' AS start,
                     ($1::date + 1)::timestamp AT TIME ZONE 'Europe/Berlin' AS stop,
                     ($1::date - 6)::timestamp AT TIME ZONE 'Europe/Berlin' AS week),
people AS (
  SELECT a.email IS NULL AS guest, a.device_origin, a.created_at,
         EXISTS (SELECT 1 FROM billing_subscriptions b WHERE b.account_id=a.id
                  AND b.status IN ('active','trialing','past_due')) AS paying,
         a.plan <> 'free' OR EXISTS (SELECT 1 FROM promo_grants g WHERE g.account_id=a.id AND g.expires_at > $2) AS plus,
         greatest(CASE WHEN a.device_origin THEN a.last_seen_at END,
                  (SELECT max(d.last_seen_at) FROM account_devices d WHERE d.account_id=a.id)) AS seen
    FROM accounts a WHERE NOT a.synthetic)
SELECT json_build_object(
  'guests', count(*) FILTER (WHERE guest),
  'plus_paid', count(*) FILTER (WHERE NOT guest AND paying),
  'plus_free', count(*) FILTER (WHERE NOT guest AND NOT paying AND plus),
  'accounts_without_plus', count(*) FILTER (WHERE NOT guest AND NOT paying AND NOT plus),
  'new_guests', count(*) FILTER (WHERE device_origin AND created_at >= start AND created_at < stop),
  'active_day_guests', count(*) FILTER (WHERE guest AND seen >= start),
  'active_day_accounts', count(*) FILTER (WHERE NOT guest AND seen >= start),
  'active_week_guests', count(*) FILTER (WHERE guest AND seen >= week),
  'active_week_accounts', count(*) FILTER (WHERE NOT guest AND seen >= week))
FROM people, span";

// Sizes as uploaded. Public profile pictures and space photos are plain files whose size the
// database does not keep; the spec names that gap.
const STORAGE: &str = "
WITH files AS (
  SELECT CASE WHEN m.purpose IN ('chat','chat_file') THEN 'chats'
              WHEN m.purpose='post' AND EXISTS (SELECT 1 FROM post_media x JOIN posts p ON p.id=x.post_id
                                                 WHERE x.object_id=m.id AND p.visibility='public') THEN 'public'
              ELSE 'other' END AS kind, m.size
    FROM media_objects m WHERE m.status <> 'expired'
  UNION ALL
  SELECT CASE WHEN conversation_id IS NULL THEN 'other' ELSE 'chats' END, size FROM attachments WHERE status <> 'expired'
  UNION ALL
  SELECT CASE WHEN purpose='transfer' THEN 'other' ELSE 'backups' END, size FROM chat_blobs WHERE status <> 'retired')
SELECT json_build_object(
  'storage_public', coalesce(sum(size) FILTER (WHERE kind='public'),0)::bigint,
  'storage_chats', coalesce(sum(size) FILTER (WHERE kind='chats'),0)::bigint,
  'storage_backups', coalesce(sum(size) FILTER (WHERE kind='backups'),0)::bigint,
  'storage_other', coalesce(sum(size) FILTER (WHERE kind='other'),0)::bigint,
  'database_bytes', pg_database_size(current_database()))
FROM files";

/// What running subscriptions bring in a month after payment fees and VAT, in cents.
fn net_month_cents(s: &AppState, plan: &str, yearly: bool, apple: bool) -> f64 {
    let n = &s.settings.numbers;
    let p = &s.settings.billing.prices;
    let price = match plan {
        "plus" => p.plus,
        "pro" => p.pro,
        "max" => p.max,
        _ => return 0.0,
    };
    let (gross, months) = if yearly {
        (price.year as f64, 12.0)
    } else {
        (price.month as f64, 1.0)
    };
    let net = if apple {
        // The apps sell one cent below the web price.
        (gross - 1.0) / (1.0 + n.vat) * (1.0 - n.apple_fee)
    } else {
        gross / (1.0 + n.vat) - gross * n.web_fee - n.web_fee_cents
    };
    (net / months).max(0.0)
}

/// The estimated cost of a month in cents, from totals: fixed, storage above what is included,
/// and the last 30 days' checks.
fn cost_cents(n: &NumbersSettings, stored: f64, photos: i64, videos: i64) -> f64 {
    let over = (stored / GIB * n.storage_copies - n.storage_included_gib).max(0.0);
    n.server_cents
        + n.storage_base_cents
        + over / 1024.0 * n.storage_cents_per_tib
        + photos as f64 * n.photo_cents
        + videos as f64 * n.video_cents
}

fn number(v: &Value, key: &str) -> i64 {
    v[key].as_i64().unwrap_or(0)
}
/// Everything stored for people, without the database itself.
fn stored(v: &Value) -> i64 {
    ["public", "chats", "backups", "other"]
        .iter()
        .map(|k| number(v, &format!("storage_{k}")))
        .sum()
}
fn people(v: &Value) -> i64 {
    ["guests", "plus_paid", "plus_free", "accounts_without_plus"]
        .iter()
        .map(|k| number(v, k))
        .sum()
}

/// Add up `day` as the server stands now.
async fn totals(s: &AppState, day: NaiveDate, now: DateTime<Utc>) -> Result<Value> {
    let mut all: Map<String, Value> = Map::new();
    let mut c = s.pool.acquire().await?;
    let people: Value = sqlx::query_scalar(PEOPLE)
        .bind(day)
        .bind(now)
        .fetch_one(&mut *c)
        .await?;
    let storage: Value = sqlx::query_scalar(STORAGE).fetch_one(&mut *c).await?;
    for part in [people, storage] {
        all.extend(part.as_object().cloned().unwrap_or_default());
    }
    all.insert(
        "guest_limit".into(),
        json!(guest_limit::limit(&mut c).await?),
    );
    for name in ["emails", "photos", "videos"] {
        let (today, month): (i64, i64) = sqlx::query_as(
            "SELECT coalesce(sum(count) FILTER (WHERE day=$1),0)::bigint, coalesce(sum(count),0)::bigint
               FROM daily_counters WHERE name=$2 AND day > $1 - 30 AND day <= $1",
        )
        .bind(day)
        .bind(name)
        .fetch_one(&mut *c)
        .await?;
        all.insert(name.into(), json!(today));
        all.insert(format!("{name}_30d"), json!(month));
    }
    let subscriptions: Vec<(String, bool, bool, i64, i64)> = sqlx::query_as(
        "SELECT b.plan, b.billing_interval='year', b.source='apple', count(*),
                count(*) FILTER (WHERE (b.anchor AT TIME ZONE 'Europe/Berlin')::date=$1)
           FROM billing_subscriptions b JOIN accounts a ON a.id=b.account_id
          WHERE b.status='active' AND NOT a.synthetic GROUP BY 1,2,3",
    )
    .bind(day)
    .fetch_all(&mut *c)
    .await?;
    let (mut income, mut new_plus) = (0.0, 0);
    for (plan, yearly, apple, n, new) in subscriptions {
        income += net_month_cents(s, &plan, yearly, apple) * n as f64;
        new_plus += new;
    }
    all.insert("new_plus".into(), json!(new_plus));
    all.insert("income_month_cents".into(), json!(income.round() as i64));
    let mut all = Value::Object(all);
    let cost = cost_cents(
        &s.settings.numbers,
        stored(&all) as f64,
        number(&all, "photos_30d"),
        number(&all, "videos_30d"),
    );
    all["cost_month_cents"] = json!(cost.round() as i64);
    Ok(all)
}

/// Yesterday's totals, once. Days nobody collected are kept as missed, with the one number that
/// can still be counted; they are never zero.
async fn collect(s: &AppState, now: DateTime<Utc>, today: NaiveDate, hour: u32) -> Result<()> {
    let Some(day) = today.pred_opt() else {
        return Ok(());
    };
    let last: Option<NaiveDate> = sqlx::query_scalar("SELECT max(day) FROM daily_totals")
        .fetch_one(&s.pool)
        .await?;
    if last.is_some_and(|last| last >= day) {
        return Ok(());
    }
    if let Some(last) = last {
        sqlx::query(
            "INSERT INTO daily_totals(day,collected_at,missed,totals)
             SELECT d::date, $3, true, jsonb_build_object('new_guests',
                    (SELECT count(*) FROM accounts a WHERE a.device_origin AND NOT a.synthetic
                       AND (a.created_at AT TIME ZONE 'Europe/Berlin')::date=d::date))
               FROM generate_series($1::date + 1, $2::date - 1, interval '1 day') d
             ON CONFLICT DO NOTHING",
        )
        .bind(last)
        .bind(day)
        .bind(now)
        .execute(&s.pool)
        .await?;
    }
    let totals = totals(s, day, now).await?;
    sqlx::query(
        "INSERT INTO daily_totals(day,collected_at,late,totals) VALUES($1,$2,$3,$4) ON CONFLICT DO NOTHING",
    )
    .bind(day)
    .bind(now)
    .bind(hour >= LATE_HOUR)
    .bind(totals)
    .execute(&s.pool)
    .await?;
    sqlx::query("DELETE FROM daily_counters WHERE day < $1 - 60")
        .bind(today)
        .execute(&s.pool)
        .await?;
    // The messages repeat the totals; the totals themselves stay.
    sqlx::query("DELETE FROM operator_messages WHERE day < $1 - 60")
        .bind(today)
        .execute(&s.pool)
        .await?;
    Ok(())
}

/// One collected day, newest first: `{day, missed, late, totals}`.
pub async fn days(s: &AppState, n: i64) -> Result<Vec<Value>> {
    Ok(sqlx::query_scalar(
        "SELECT json_build_object('day',day,'missed',missed,'late',late,'totals',totals)
           FROM daily_totals ORDER BY day DESC LIMIT $1",
    )
    .bind(n)
    .fetch_all(&s.pool)
    .await?)
}

// ---- messages -----------------------------------------------------------------------------

/// The private webhook; development servers may use a stand-in on this machine.
fn webhook(s: &AppState) -> Option<reqwest::Url> {
    let config = s.settings.numbers_discord_webhook.as_deref();
    if let (true, Some(url)) = (
        s.settings.development,
        config.and_then(|c| reqwest::Url::parse(c).ok()),
    ) {
        if url.host_str() == Some("127.0.0.1") {
            return Some(url);
        }
    }
    crate::diagnostic_reports::private_discord_url(config)
}

struct Message<'a> {
    cause: &'a str,
    about: String,
    subject: String,
    body: String,
    /// Stay quiet when the same cause about the same thing went out within this many days.
    quiet_days: i32,
}

/// Queue a message once per cause, day and channel.
async fn queue(s: &AppState, day: NaiveDate, channels: &[&str], m: Message<'_>) -> Result<()> {
    for channel in channels {
        let configured = match *channel {
            "email" => s.settings.moderation.admin_email.is_some(),
            _ => webhook(s).is_some(),
        };
        if !configured {
            continue;
        }
        sqlx::query(
            "INSERT INTO operator_messages(cause,day,channel,about,subject,body)
             SELECT $1,$2,$3,$4,$5,$6 WHERE NOT EXISTS (SELECT 1 FROM operator_messages
               WHERE cause=$1 AND channel=$3 AND about=$4 AND day > $2::date - $7 AND day < $2)
             ON CONFLICT DO NOTHING",
        )
        .bind(m.cause)
        .bind(day)
        .bind(channel)
        .bind(&m.about)
        .bind(&m.subject)
        .bind(&m.body)
        .bind(m.quiet_days)
        .execute(&s.pool)
        .await?;
    }
    Ok(())
}

async fn warn(s: &AppState, day: NaiveDate, m: Message<'_>) -> Result<()> {
    queue(s, day, &["email", "discord"], m).await
}

/// Send what is due. Each message is claimed first, so two workers cannot both send it; a
/// refused one is tried again later, at most [`MAX_ATTEMPTS`] times.
async fn deliver(s: &AppState, now: DateTime<Utc>, today: NaiveDate) -> Result<()> {
    loop {
        let row = sqlx::query(
            "UPDATE operator_messages m SET state='sending', attempts=attempts+1
               FROM (SELECT cause,day,channel FROM operator_messages
                      WHERE state='waiting' AND next_attempt_at <= $1
                      ORDER BY next_attempt_at LIMIT 1 FOR UPDATE SKIP LOCKED) due
              WHERE m.cause=due.cause AND m.day=due.day AND m.channel=due.channel
              RETURNING m.cause, m.day, m.channel, m.subject, m.body, m.attempts",
        )
        .bind(now)
        .fetch_optional(&s.pool)
        .await?;
        let Some(row) = row else { return Ok(()) };
        let (cause, channel): (String, String) = (row.get("cause"), row.get("channel"));
        let (subject, body): (String, String) = (row.get("subject"), row.get("body"));
        let sent = if channel == "email" {
            match &s.settings.moderation.admin_email {
                Some(to) => crate::email::to_admin(
                    s,
                    to,
                    (subject, body),
                    json!({"kind":"numbers","cause":cause}),
                )
                .await
                .is_ok(),
                None => false,
            }
        } else {
            match webhook(s) {
                Some(url) => {
                    // Discord takes at most 2,000 characters.
                    let text: String = format!("**{subject}**\n{body}")
                        .chars()
                        .take(1900)
                        .collect();
                    crate::diagnostic_reports::send_discord(url, &text).await
                }
                None => false,
            }
        };
        let state = if sent {
            "sent"
        } else if row.get::<i32, _>("attempts") >= MAX_ATTEMPTS {
            "failed"
        } else {
            "waiting"
        };
        sqlx::query(
            "UPDATE operator_messages SET state=$4, next_attempt_at=$5::timestamptz + make_interval(mins=>$6)
              WHERE cause=$1 AND day=$2 AND channel=$3",
        )
        .bind(&cause)
        .bind(row.get::<NaiveDate, _>("day"))
        .bind(&channel)
        .bind(state)
        .bind(now)
        .bind(RETRY_MINUTES)
        .execute(&s.pool)
        .await?;
        if state == "failed" {
            eprintln!("operator message {cause} could not be sent by {channel}");
            if cause == "daily" || cause == "weekly" {
                report_failed(s, today, &format!("The {cause} report could not be sent by {channel} after {MAX_ATTEMPTS} attempts.")).await?;
            }
        }
    }
}

async fn report_failed(s: &AppState, day: NaiveDate, what: &str) -> Result<()> {
    warn(
        s,
        day,
        Message {
            cause: "report_failed",
            about: String::new(),
            subject: format!("{}: a daily report failed", s.settings.product_name),
            body: format!("{what}\n\nThe totals that were collected are on the server:\n\n  socialhub-server numbers"),
            quiet_days: 1,
        },
    )
    .await
}

// ---- warnings -----------------------------------------------------------------------------

fn gib(bytes: i64) -> String {
    format!("{:.1} GB", bytes as f64 / GIB)
}
fn euro(cents: i64) -> String {
    format!("€{:.2}", cents as f64 / 100.0)
}

async fn guest_warnings(s: &AppState, now: DateTime<Utc>, today: NaiveDate) -> Result<()> {
    let n = &s.settings.numbers;
    let product = &s.settings.product_name;
    let mut c = s.pool.acquire().await?;
    let (guests, limit) = (
        guest_limit::count(&mut c).await?,
        guest_limit::limit(&mut c).await?,
    );
    let hour: i64 = sqlx::query_scalar(
        "SELECT count(*) FROM accounts WHERE device_origin AND NOT synthetic AND created_at > $1::timestamptz - interval '1 hour' AND created_at <= $1",
    )
    .bind(now)
    .fetch_one(&mut *c)
    .await?;
    let usual: f64 = sqlx::query_scalar(
        "SELECT coalesce(avg((totals->>'new_guests')::float8),0) / 24 FROM daily_totals WHERE day >= $1::date - 14",
    )
    .bind(today)
    .fetch_one(&mut *c)
    .await?;
    drop(c);
    // Only the higher step: passing both at once is one piece of news.
    let step = [95, 80]
        .into_iter()
        .find(|step| limit > 0 && guests * 100 >= limit * step);
    if let Some(step) = step {
        let cause = if step == 95 { "guests_95" } else { "guests_80" };
        warn(
            s,
            today,
            Message {
                cause,
                about: limit.to_string(),
                subject: format!("{product}: {guests} of {limit} guest places are taken"),
                body: format!(
                    "{step} % of the guest limit is reached. {hour} new guests came in the last hour.\n\nWhen it is full, new people can only sign up for Plus. Existing guests are not affected.\n\nRaise it on the server, without a release:\n\n  app-secret guest-limit set {}",
                    limit * 2
                ),
                quiet_days: 7,
            },
        )
        .await?;
    }
    if hour >= n.spike_min && hour as f64 >= usual * n.spike_factor {
        warn(
            s,
            today,
            Message {
                cause: "guests_spike",
                about: String::new(),
                subject: format!("{product}: {hour} new guests in one hour"),
                body: format!(
                    "Usual is {usual:.1} an hour. {guests} of {limit} guest places are taken.\n\nA big event explains this. If there is none, someone may be filling the places."
                ),
                quiet_days: 1,
            },
        )
        .await?;
    }
    Ok(())
}

/// Whether `new` grew far faster than the number of people did: by more than a quarter on top of
/// twice their growth.
fn outgrows(old: i64, new: i64, people_old: i64, people_new: i64) -> bool {
    let growth = |a: i64, b: i64| (b - a) as f64 / a.max(1) as f64;
    growth(old, new) > 0.25 + 2.0 * growth(people_old, people_new).max(0.0)
}

async fn growth_warnings(s: &AppState, today: NaiveDate) -> Result<()> {
    let n = &s.settings.numbers;
    let product = &s.settings.product_name;
    let row: Option<(Value, Value)> = sqlx::query_as(
        "SELECT a.totals, b.totals FROM daily_totals a, daily_totals b
          WHERE a.day=$1::date - 1 AND NOT a.missed AND NOT b.missed
            AND b.day BETWEEN $1::date - 14 AND $1::date - 8 ORDER BY b.day DESC LIMIT 1",
    )
    .bind(today)
    .fetch_optional(&s.pool)
    .await?;
    let Some((new, old)) = row else { return Ok(()) };
    let (from, to) = (people(&old), people(&new));
    let (stored_old, stored_new) = (stored(&old), stored(&new));
    if (stored_new - stored_old) as f64 >= n.storage_growth_gib * GIB
        && outgrows(stored_old, stored_new, from, to)
    {
        let kinds = ["public", "chats", "backups", "other"]
            .map(|k| {
                let key = format!("storage_{k}");
                format!(
                    "{k}: {} (before: {})",
                    gib(number(&new, &key)),
                    gib(number(&old, &key))
                )
            })
            .join("\n");
        warn(
            s,
            today,
            Message {
                cause: "storage_growth",
                about: String::new(),
                subject: format!("{product}: storage grows much faster than people"),
                body: format!(
                    "In a week storage went from {} to {}, people from {from} to {to}.\n\n{kinds}",
                    gib(stored_old),
                    gib(stored_new)
                ),
                quiet_days: 7,
            },
        )
        .await?;
    }
    let (cost_old, cost_new) = (
        number(&old, "cost_month_cents"),
        number(&new, "cost_month_cents"),
    );
    if (cost_new - cost_old) as f64 >= n.cost_growth_cents && outgrows(cost_old, cost_new, from, to)
    {
        warn(
            s,
            today,
            Message {
                cause: "cost_growth",
                about: String::new(),
                subject: format!("{product}: costs grow much faster than people"),
                body: format!(
                    "The estimated cost of a month went from {} to {} in a week, people from {from} to {to}.\n\nPhotos checked in 30 days: {}. Videos: {}. Storage: {}.",
                    euro(cost_old),
                    euro(cost_new),
                    number(&new, "photos_30d"),
                    number(&new, "videos_30d"),
                    gib(stored_new)
                ),
                quiet_days: 7,
            },
        )
        .await?;
    }
    Ok(())
}

// ---- reports ------------------------------------------------------------------------------

/// A day in a few lines. The approved look replaces this text.
fn day_text(day: NaiveDate, t: &Value, before: Option<&Value>) -> String {
    let change = |key: &str| match before.and_then(|b| b[key].as_i64()) {
        Some(old) => format!(" ({:+})", number(t, key) - old),
        None => String::new(),
    };
    format!(
        "{}\nGuests: {} of {}{}\nPlus: {} paid{}, {} free of charge\nActive: {} that day, {} in 7 days\nStorage: {}\nChecked: {} photos, {} videos. Emails: {}\nEstimated a month: costs {}, income {}",
        day.format("%a %-d %b %Y"),
        number(t, "guests"),
        number(t, "guest_limit"),
        change("guests"),
        number(t, "plus_paid"),
        change("plus_paid"),
        number(t, "plus_free"),
        number(t, "active_day_guests") + number(t, "active_day_accounts"),
        number(t, "active_week_guests") + number(t, "active_week_accounts"),
        gib(stored(t)),
        number(t, "photos"),
        number(t, "videos"),
        number(t, "emails"),
        euro(number(t, "cost_month_cents")),
        euro(number(t, "income_month_cents")),
    )
}

async fn reports(s: &AppState, today: NaiveDate, hour: u32) -> Result<()> {
    if !s.settings.numbers.reports || hour < WEEKLY_HOUR {
        return Ok(());
    }
    let rows: Vec<(NaiveDate, bool, Value)> = sqlx::query_as(
        "SELECT day,missed,totals FROM daily_totals WHERE day >= $1::date - 8 ORDER BY day DESC",
    )
    .bind(today)
    .fetch_all(&s.pool)
    .await?;
    let text = |i: usize| {
        let (day, missed, totals) = &rows[i];
        if *missed {
            return format!(
                "{}\nNot collected that day. New guests counted afterwards: {}",
                day.format("%a %-d %b %Y"),
                number(totals, "new_guests")
            );
        }
        let before = rows.get(i + 1).filter(|(_, missed, _)| !missed);
        day_text(*day, totals, before.map(|(_, _, t)| t))
    };
    let Some((newest, ..)) = rows.first() else {
        return Ok(());
    };
    if Some(*newest) != today.pred_opt() {
        return Ok(());
    }
    let product = &s.settings.product_name;
    if hour >= DAILY_HOUR {
        // A day without numbers is named in the next message.
        let n = 1 + rows[1..]
            .iter()
            .take_while(|(_, missed, _)| *missed)
            .count();
        let body = (0..n).map(text).collect::<Vec<_>>().join("\n\n");
        queue(
            s,
            today,
            &["discord"],
            Message {
                cause: "daily",
                about: String::new(),
                subject: format!("{product}: yesterday in numbers"),
                body,
                quiet_days: 0,
            },
        )
        .await?;
    }
    if today.weekday() == chrono::Weekday::Mon {
        let body = (0..rows.len().min(7))
            .map(text)
            .collect::<Vec<_>>()
            .join("\n\n");
        queue(
            s,
            today,
            &["email"],
            Message {
                cause: "weekly",
                about: String::new(),
                subject: format!("{product}: the week in numbers"),
                body,
                quiet_days: 0,
            },
        )
        .await?;
    }
    Ok(())
}

// ---- the worker ---------------------------------------------------------------------------

/// Everything that is due at `now`.
pub async fn tick(s: &AppState, now: DateTime<Utc>) -> Result<()> {
    let (today, hour) = berlin(s, now).await?;
    let collected = collect(s, now, today, hour).await;
    if let Err(e) = &collected {
        // The first hour is for retries: a restart or a short fault needs no message.
        if hour >= 1 {
            report_failed(
                s,
                today,
                &format!("Yesterday's totals could not be collected ({}).", e.detail),
            )
            .await?;
        }
    }
    guest_warnings(s, now, today).await?;
    if collected.is_ok() {
        growth_warnings(s, today).await?;
        reports(s, today, hour).await?;
    }
    deliver(s, now, today).await?;
    collected
}

/// Called from the worker's loop; looks at most once a minute.
pub async fn run(s: &AppState) -> Result<()> {
    static NEXT: AtomicI64 = AtomicI64::new(0);
    let now = s.now();
    if now.timestamp() < NEXT.load(Ordering::Relaxed) {
        return Ok(());
    }
    NEXT.store(now.timestamp() + TICK_SECONDS, Ordering::Relaxed);
    tokio::time::timeout(std::time::Duration::from_secs(120), tick(s, now))
        .await
        .unwrap_or_else(|_| Err(ApiError::new(504, "numbers_timeout")))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn fixed_costs_alone_until_something_is_used() {
        let n = NumbersSettings::default();
        assert_eq!(cost_cents(&n, 0.0, 0, 0).round(), 1358.0);
        // 100 photos and 10 videos in 30 days: €1.44 + €0.66.
        assert_eq!(cost_cents(&n, 0.0, 100, 10).round(), 1568.0);
        // 512 GiB stored twice is exactly what the base fee includes; twice that is 1 TiB more.
        assert_eq!(cost_cents(&n, 512.0 * GIB, 0, 0).round(), 1358.0);
        assert_eq!(cost_cents(&n, 1024.0 * GIB, 0, 0).round(), 2005.0);
    }

    #[test]
    fn growth_is_judged_against_people() {
        assert!(outgrows(100, 200, 50, 55));
        assert!(
            !outgrows(100, 200, 50, 100),
            "twice the people, twice the storage"
        );
        assert!(!outgrows(100, 120, 50, 50), "a fifth more is not alarming");
    }
}
