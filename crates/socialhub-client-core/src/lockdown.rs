//! Lockdown mode, client side (docs/specs/lockdown.md, LD-4..LD-9, LD-12, LD-13).
//!
//! - **The flag** is the boolean [`SETTING`] in the encrypted `preferences` record
//!   (preferences.rs), written in every save (false when unset) and padded so the record's size
//!   never depends on it. The server never gets a lockdown field or endpoint. Guests keep it on
//!   the device (`state.lockdown_on`).
//! - **Ordinary settings**: switching on does not change them itself. [`Client::lockdown_plan`]
//!   lists the changes (last seen, check-ins, directory listing, event attendance); the apps send
//!   each through its usual call, spaced randomly, so the server sees ordinary setting changes
//!   and no burst. The earlier values stay on this device (`state.lockdown_restore`); switching
//!   off plans their restore, which the apps apply only after the user confirms.
//! - **Meeting places**: switching on keeps, blurs (city and month) or deletes the places and
//!   dates already saved for contacts and shared with connections.
//! - **Views**: pure helpers for the "where did you meet" prompt, member lists, attendee lists
//!   and notification text, so hidden people are counted, never named.
//! - **App lock** (LD-12): a local code, Argon2id-hashed, with growing waits after wrong codes.
//!   The state is a small JSON the app stores on the device; it is never sent. A forgotten code
//!   is replaced with [`app_lock_set`] after the normal sign-in or account recovery; nothing is
//!   wiped.
use crate::contact_model::Edit;
use crate::{Client, Transport};
use anyhow::{ensure, Context, Result};
use base64::{engine::general_purpose::STANDARD, Engine};
use serde_json::{json, Map, Value};

/// The flag in the encrypted preferences record.
pub const SETTING: &str = "lockdown";
/// The meeting-place choices when switching on.
pub const PLACE_CHOICES: [&str; 3] = ["keep", "blur", "delete"];
/// Whether a post record is end-to-end encrypted. Anything unclear counts as public.
pub(crate) fn encrypted(record: &Value) -> bool {
    record["header"]["visibility"] == "private"
}

/// A finished notification preview with its sender's name blanked: as many spaces as the name took
/// bytes, so the sealed size is the same as with the name. Receivers show their generic text.
pub fn without_name(preview: &[u8]) -> Result<Vec<u8>> {
    let mut fields: Value = serde_json::from_slice(preview)?;
    let bytes = fields["from"].to_string().len() - 2;
    fields["from"] = json!(" ".repeat(bytes));
    socialhub_crypto::canonical(&fields)
}

/// The label key the apps show for a hidden person ("Someone").
pub const SOMEONE: &str = "someone";
/// Notification text in lockdown.
pub const GENERIC_NOTIFICATION: &str = "New message";
/// The ordinary settings lockdown changes, and nothing else (LD-13).
pub const PLAN_SETTINGS: [&str; 5] = [
    "last_seen",
    "checkins",
    "directory",
    "message_requests",
    "event_audience",
];

const RESTORE: &str = "lockdown_restore";

/// The value a setting takes in lockdown.
fn lockdown_value(setting: &str) -> Value {
    match setting {
        "event_audience" => json!("nobody"),
        _ => json!(false),
    }
}

/// One plan step: the setting, its new value and the existing app command that sets it.
fn step(setting: &str, value: &Value) -> Option<Value> {
    let (command, args) = match setting {
        "last_seen" => ("last_seen_set", json!({"on": value.as_bool()?})),
        "checkins" => (
            "checkin_settings_set",
            json!({"change": {"enabled": value.as_bool()?}}),
        ),
        "directory" => (
            "discovery_settings_set",
            json!({"listed": value.as_bool()?}),
        ),
        // Only people with a code or link can make contact.
        "message_requests" => (
            "discovery_settings_set",
            json!({"message_requests": value.as_bool()?}),
        ),
        "event_audience" => {
            let audience = value.as_str()?;
            if !crate::event_marks::AUDIENCES.contains(&audience) {
                return None;
            }
            ("event_audience", json!({"audience": audience}))
        }
        _ => return None,
    };
    Some(json!({"setting": setting, "value": value, "command": command, "args": args}))
}

/// Whether the "where did you meet" prompt (and any automatic place or time) is used for a
/// pair: never when either person is in lockdown. `mine`: this account's prompt is on (not in
/// lockdown); `theirs`: the other person's, from their peer card (missing on older cards: on).
pub fn asks_where_met(mine: bool, theirs: Option<bool>) -> bool {
    mine && theirs != Some(false)
}

/// A meeting place blurred to its city and month: `{"name": city, "city", "country"?,
/// "date": "YYYY-MM"?}`. Null when no city or country is known (nothing coarse is left).
pub fn blur_place(place: &Value) -> Value {
    if !place.is_object() {
        return Value::Null;
    }
    let text = |key: &str| {
        place[key]
            .as_str()
            .map(str::trim)
            .filter(|t| !t.is_empty())
            .map(str::to_owned)
    };
    let city = text("city");
    let country = text("country");
    let Some(name) = city.clone().or_else(|| country.clone()) else {
        return Value::Null;
    };
    let mut out = Map::new();
    out.insert("name".into(), json!(name));
    if let Some(city) = city {
        out.insert("city".into(), json!(city));
    }
    if let Some(country) = country {
        out.insert("country".into(), json!(country));
    }
    if let Some(date) = place["date"].as_str() {
        let month = date.get(..7).filter(|_| date.len() >= 7).unwrap_or(date);
        if crate::contact_model::valid_date(month) {
            out.insert("date".into(), json!(month));
        }
    }
    Value::Object(out)
}

/// A place after the user's choice: kept, blurred or deleted (null).
pub fn apply_place_choice(place: &Value, choice: &str) -> Value {
    match choice {
        "blur" => blur_place(place),
        "delete" => Value::Null,
        _ => place.clone(),
    }
}

/// A member list as one viewer sees it. A member who hides (`hidden`) is shown only to people
/// they have met (`met_ids`); everyone else gets a count. `{"shown": [members], "others": n}`.
pub fn member_view(
    members: &[Value],
    met_ids: &[String],
    hidden: impl Fn(&Value) -> bool,
) -> Value {
    let mut shown = vec![];
    let mut others = 0u64;
    for member in members {
        let met = member["id"]
            .as_str()
            .is_some_and(|id| met_ids.iter().any(|m| m == id));
        if !hidden(member) || met {
            shown.push(member.clone());
        } else {
            others += 1;
        }
    }
    json!({"shown": shown, "others": others})
}

/// What a community admin sees of a member: the public username and picture only, never the
/// private name.
pub fn admin_member(member: &Value) -> Value {
    json!({"id": member["id"], "username": member["username"], "picture": member["picture"]})
}

/// An attendee list: hidden attendees are counted, never named.
/// `{"shown": [attendees], "someone": n, "label": "someone"}`.
pub fn hidden_attendees(attendees: &[Value], hidden: impl Fn(&Value) -> bool) -> Value {
    let (hide, shown): (Vec<&Value>, Vec<&Value>) = attendees.iter().partition(|a| hidden(a));
    json!({"shown": shown, "someone": hide.len(), "label": SOMEONE})
}

/// The notification text: the generic "New message" in lockdown.
pub fn notification_text(lockdown: bool, text: &str) -> String {
    if lockdown {
        GENERIC_NOTIFICATION.to_owned()
    } else {
        text.to_owned()
    }
}

// ---- app lock ------------------------------------------------------------------------------

/// Wrong codes allowed before the first wait.
pub const FREE_TRIES: u64 = 5;
/// Waits after the free tries (ms); the last one repeats.
pub const WAITS_MS: [u64; 5] = [30_000, 60_000, 300_000, 900_000, 3_600_000];
const CODE_MIN: usize = 4;
const CODE_MAX: usize = 64;

/// The wait after `failures` wrong codes in a row.
pub fn app_lock_wait(failures: u64) -> u64 {
    if failures < FREE_TRIES {
        return 0;
    }
    let index = (failures - FREE_TRIES) as usize;
    WAITS_MS[index.min(WAITS_MS.len() - 1)]
}

fn hash(code: &str, salt: &[u8]) -> Result<String> {
    Ok(STANDARD.encode(socialhub_crypto::pin_hash(code, salt)?))
}

/// A new app lock state for `code`: `{"v":1,"salt","hash","failures":0,"until":0}`.
pub fn app_lock_set(code: &str) -> Result<Value> {
    let chars = code.chars().count();
    ensure!(
        (CODE_MIN..=CODE_MAX).contains(&chars) && !code.chars().any(char::is_control),
        "invalid_app_code"
    );
    let salt = *uuid::Uuid::new_v4().as_bytes();
    Ok(
        json!({"v": 1, "salt": STANDARD.encode(salt), "hash": hash(code, &salt)?,
        "failures": 0, "until": 0}),
    )
}

/// Check a code at `now_ms`. Answers `{"ok", "state", "wait_ms"}`: the app stores `state`.
/// While a wait runs, no code is checked.
pub fn app_lock_verify(state: &Value, code: &str, now_ms: u64) -> Result<Value> {
    ensure!(state["v"] == 1, "invalid_app_lock");
    let salt = STANDARD.decode(state["salt"].as_str().context("invalid_app_lock")?)?;
    let stored = state["hash"].as_str().context("invalid_app_lock")?;
    let failures = state["failures"].as_u64().unwrap_or(0);
    let until = state["until"].as_u64().unwrap_or(0);
    if now_ms < until {
        return Ok(json!({"ok": false, "state": state, "wait_ms": until - now_ms}));
    }
    let given = hash(code, &salt)?;
    let same = given.len() == stored.len()
        && given
            .bytes()
            .zip(stored.bytes())
            .fold(0u8, |acc, (a, b)| acc | (a ^ b))
            == 0;
    let mut next = state.clone();
    if same {
        next["failures"] = json!(0);
        next["until"] = json!(0);
        return Ok(json!({"ok": true, "state": next, "wait_ms": 0}));
    }
    let failures = failures + 1;
    let wait = app_lock_wait(failures);
    next["failures"] = json!(failures);
    next["until"] = json!(now_ms + wait);
    Ok(json!({"ok": false, "state": next, "wait_ms": wait}))
}

impl<T: Transport> Client<T> {
    /// Whether this account is in lockdown, without asking the server (the last read value).
    pub fn lockdown_cached(&self) -> bool {
        self.state["lockdown_on"] == true
    }

    /// Whether this account is in lockdown, read again before something that can't be taken back:
    /// another device may have switched it on. Without an answer the last known value counts.
    pub(crate) fn lockdown_now(&mut self) -> bool {
        self.lockdown()
            .map_or_else(|_| self.lockdown_cached(), |state| state["on"] == true)
    }

    /// Like `lockdown_now`, but fails when nobody knows: this device never read the switch and
    /// can't now (LD-22).
    pub(crate) fn lockdown_certain(&mut self) -> Result<bool> {
        match self.lockdown() {
            Ok(state) => Ok(state["on"] == true),
            Err(error) if self.state["lockdown_on"].is_null() => Err(error),
            Err(_) => Ok(self.lockdown_cached()),
        }
    }

    /// `{"on": bool}` from the encrypted record (guests: this device).
    pub fn lockdown(&mut self) -> Result<Value> {
        if self.is_anonymous() || self.token.is_null() {
            return Ok(json!({"on": self.lockdown_cached()}));
        }
        let on = self.preferences()?[SETTING] == true;
        Ok(json!({"on": on}))
    }

    /// The current values of the ordinary settings (those this account can read).
    fn ordinary_settings(&mut self) -> Map<String, Value> {
        let mut values = Map::new();
        if self.is_anonymous() || self.token.is_null() {
            return values;
        }
        let prefs = self.preferences().unwrap_or(Value::Null);
        values.insert(
            "last_seen".into(),
            json!(prefs[crate::last_seen::SETTING]
                .as_bool()
                .unwrap_or(crate::last_seen::LAST_SEEN_DEFAULT)),
        );
        let checkins = crate::checkins::settings_of(&prefs[crate::checkins::SETTINGS]);
        values.insert("checkins".into(), checkins["enabled"].clone());
        if let Ok(discovery) = self.discovery_settings() {
            if let Some(listed) = discovery["listed"].as_bool() {
                values.insert("directory".into(), json!(listed));
            }
            if let Some(open) = discovery["message_requests"].as_bool() {
                values.insert("message_requests".into(), json!(open));
            }
        }
        let audience = prefs[crate::event_marks::AUDIENCE]
            .as_str()
            .filter(|a| crate::event_marks::AUDIENCES.contains(a))
            .unwrap_or(crate::event_marks::DEFAULT_AUDIENCE);
        values.insert("event_audience".into(), json!(audience));
        values
    }

    /// Switch lockdown on or off. Writes only the flag (and, switching on, keeps the earlier
    /// values of the ordinary settings on this device and applies `places` to existing meeting
    /// places). The ordinary settings change through [`Client::lockdown_plan`].
    pub fn set_lockdown(&mut self, on: bool, places: &str) -> Result<Value> {
        ensure!(PLACE_CHOICES.contains(&places), "invalid_place_choice");
        let was_on = self.lockdown()?["on"] == true;
        if on && !was_on {
            let earlier = self.ordinary_settings();
            self.state[RESTORE] = Value::Object(earlier);
        }
        if !(self.is_anonymous() || self.token.is_null()) {
            self.update_preference(SETTING, |_| Ok(json!(on)))?;
            self.receipt_prefs = None;
        }
        if !on && !self.state["profile"]["drawing"].is_null() {
            // A drawing belongs to lockdown mode: the face photo, if there is one, comes back.
            // Best effort; without the setting a stored drawing no longer counts, and the record
            // follows with the next code.
            let _ = self.set_drawn_picture(&Value::Null);
            self.bump_card_version();
        }
        self.state["lockdown_on"] = json!(on);
        let changed = if on && places != "keep" {
            self.apply_places(places)?
        } else {
            0
        };
        self.persist()?;
        Ok(json!({"on": on, "places_changed": changed}))
    }

    /// Keep, blur or delete the saved meeting places and dates: contact records and the places
    /// shared with connections (both people see the latest edit).
    fn apply_places(&mut self, choice: &str) -> Result<u64> {
        let mut changed = 0;
        for id in self.visible_ids() {
            let Some(doc) = self.contact_doc(&id)? else {
                continue;
            };
            let met = doc.field("met").clone();
            if !met.is_object() {
                continue;
            }
            let next = apply_place_choice(&met, choice);
            if next == met {
                continue;
            }
            let mut edit = Edit::default();
            edit.fields.insert("met".into(), next);
            self.contact_edit(Some(&id), edit, None, false)?;
            changed += 1;
        }
        let shared: Vec<(String, Value)> = self.state["shared_meeting_places"]
            .as_object()
            .map(|m| m.iter().map(|(k, v)| (k.clone(), v.clone())).collect())
            .unwrap_or_default();
        for (peer, place) in shared {
            if !place.is_object() {
                continue;
            }
            let next = apply_place_choice(&place, choice);
            if next != place {
                // Best effort: the contact edit above reaches linked connections anyway.
                let _ = self.share_meeting_place(&peer, next);
                changed += 1;
            }
        }
        Ok(changed)
    }

    /// The ordinary setting changes for switching on (`on`) or restoring the earlier values
    /// (off): `[{"setting", "value", "command", "args"}]`, only those that differ now. The apps
    /// send each through `command` with `args`, spaced randomly, after confirmation.
    pub fn lockdown_plan(&mut self, on: bool) -> Result<Value> {
        let current = self.ordinary_settings();
        let restore = self.state[RESTORE].clone();
        let mut plan = vec![];
        for setting in PLAN_SETTINGS {
            let Some(now) = current.get(setting) else {
                continue;
            };
            let target = if on {
                lockdown_value(setting)
            } else {
                match restore.get(setting) {
                    Some(v) if !v.is_null() => v.clone(),
                    _ => continue,
                }
            };
            if &target != now {
                plan.extend(step(setting, &target));
            }
        }
        Ok(Value::from(plan))
    }

    /// Whether to ask "where did you meet" with a person whose card says `theirs`.
    pub fn lockdown_where_met(&mut self, theirs: Option<bool>) -> Result<Value> {
        let mine = self.lockdown()?["on"] != true;
        Ok(json!({"ask": asks_where_met(mine, theirs)}))
    }
}
