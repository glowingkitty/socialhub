//! What a client hands in and gets back. Ids only go in and out; texts are the client's job
//! (docs/i18n.md), so a plan names a reason and never a sentence.
use serde::{Deserialize, Serialize};
use std::collections::{BTreeMap, BTreeSet};

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, PartialOrd, Ord, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Relation {
    Close,
    Met,
    #[default]
    Other,
}

/// Where someone is, as People works it out (docs/specs/people-location.md).
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Place {
    InTown,
    Local,
    #[default]
    Elsewhere,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct Birthday {
    pub m: u32,
    pub d: u32,
}

#[derive(Clone, Debug, Default, Deserialize)]
#[serde(default)]
pub struct Person {
    pub id: String,
    pub relation: Relation,
    pub place: Place,
    /// When they shared the city they are in now.
    pub arrived_ms: Option<i64>,
    /// When someone who lives here came back.
    pub returned_ms: Option<i64>,
    pub met_ms: Option<i64>,
    pub met_event: Option<String>,
    /// The last message or call either way.
    pub last_talk_ms: Option<i64>,
    /// They wrote last and wait for an answer.
    pub needs_reply: bool,
    pub birthday: Option<Birthday>,
    pub interests: BTreeSet<String>,
    /// Every UTC offset (minutes) that is possible where they are. Empty: not known.
    pub utc_offsets: Vec<i32>,
    /// Blocked, muted or hidden: never on Home.
    pub excluded: bool,
}

#[derive(Clone, Debug, Default, Deserialize)]
#[serde(default)]
pub struct Chat {
    pub id: String,
    /// The other person of a 1:1 chat; none for a group.
    pub person: Option<String>,
    pub last_ms: i64,
    pub needs_reply: bool,
    /// Muted, archived, a message request, or with a blocked person.
    pub excluded: bool,
}

#[derive(Clone, Debug, Default, Deserialize)]
#[serde(default)]
pub struct Event {
    pub id: String,
    pub start_ms: i64,
    pub end_ms: i64,
    /// This account joined it.
    pub going: bool,
    /// Who goes, already limited to what the event's own rules let this account see.
    pub people: Vec<String>,
    pub interests: BTreeSet<String>,
    /// None: no known place (online, or hidden).
    pub distance_km: Option<f64>,
    /// Cancelled, hidden, or by a blocked host.
    pub excluded: bool,
}

#[derive(Clone, Debug, Default, Deserialize)]
#[serde(default)]
pub struct Post {
    pub id: String,
    pub author: String,
    pub at_ms: i64,
    /// Seen on this device (never sent anywhere).
    pub seen: bool,
    pub excluded: bool,
}

#[derive(Clone, Debug, Default, Deserialize)]
#[serde(default)]
pub struct Space {
    pub id: String,
    pub interests: BTreeSet<String>,
    pub open_now: bool,
    pub distance_km: Option<f64>,
    pub excluded: bool,
}

#[derive(Clone, Debug, Default, Deserialize)]
#[serde(default)]
pub struct Checkin {
    pub event: String,
    pub ends_ms: i64,
    /// Who is checked in there too.
    pub here: Vec<String>,
}

/// A mark of the synced catch-up state (docs/specs/catch-up-nudges.md); whole seconds.
#[derive(Clone, Debug, Default, Deserialize)]
#[serde(default, rename_all = "camelCase")]
pub struct Mark {
    pub nudged_at: Option<i64>,
    pub skip_until: Option<i64>,
    pub never: bool,
}

/// A catch-up reminder this device has booked.
#[derive(Clone, Debug, Default, Deserialize)]
#[serde(default)]
pub struct Booked {
    pub person: String,
    pub at_ms: i64,
}

#[derive(Clone, Debug, Default, Deserialize)]
#[serde(default)]
pub struct Input {
    pub now_ms: i64,
    /// This device's offset from UTC now, in minutes.
    pub utc_offset: i32,
    pub interests: BTreeSet<String>,
    pub people: Vec<Person>,
    pub chats: Vec<Chat>,
    pub events: Vec<Event>,
    pub posts: Vec<Post>,
    pub spaces: Vec<Space>,
    pub checkin: Option<Checkin>,
    pub checkins_off: bool,
    pub marks: BTreeMap<String, Mark>,
    pub booked: Vec<Booked>,
    pub history: History,
}

/// What this device showed, kept sealed on it and nowhere else.
#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct History {
    /// The part of the day the current picks belong to (day × 3 + slot).
    pub slot: i64,
    /// When the current picks were first made.
    pub since_ms: i64,
    pub current: BTreeSet<String>,
    pub previous: BTreeSet<String>,
    /// Catch-up people and the day they were shown.
    pub catch_ups: BTreeMap<String, i64>,
    /// "Not now": hidden before this day. "Don't suggest again": `NEVER`.
    pub hidden: BTreeMap<String, i64>,
}

/// "Not now" or "Don't suggest again" on a card; the answer is the new history.
#[derive(Clone, Debug, Default, Deserialize)]
#[serde(default)]
pub struct Hide {
    pub history: History,
    pub key: String,
    pub now_ms: i64,
    pub utc_offset: i32,
    pub for_good: bool,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum Slot {
    Morning,
    Afternoon,
    Evening,
}

#[derive(Clone, Debug, PartialEq, Serialize)]
#[serde(rename_all = "snake_case", tag = "kind")]
pub enum Greeting {
    GoodMorning,
    /// "Monday afternoon in Berlin"; weekday 0 is Monday.
    PartOfDay {
        weekday: i64,
        slot: Slot,
    },
    /// "Sunday in Berlin": a day without plans.
    Day {
        weekday: i64,
    },
    AtEvent {
        event: String,
    },
    MetYesterday {
        event: String,
        count: usize,
    },
    GoodToSeeYou,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum Kind {
    Going,
    OnNow,
    AlsoGoing,
    HereNow,
    MyCode,
    AfterThis,
    Chats,
    InTown,
    CatchUp,
    Week,
    Tomorrow,
    Friends,
    CloseFriends,
    SayMore,
    StayInTouch,
    SeeAgain,
    BringPeople,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum When {
    Today,
    Tonight,
    Tomorrow,
    Yesterday,
    Later,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum ChatButton {
    AskFirst,
    SayHi,
    Reply,
}

#[derive(Clone, Debug, PartialEq, Serialize)]
pub struct Card {
    /// What "Not now" and "Don't suggest again" act on.
    pub key: String,
    pub id: String,
    /// People of yours to name on an event card, or the event a person card is about.
    #[serde(skip_serializing_if = "Vec::is_empty")]
    pub people: Vec<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub event: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub chat_button: Option<ChatButton>,
    /// The chat button is the highlighted one: it is early, late or unknown where they are.
    #[serde(skip_serializing_if = "std::ops::Not::not")]
    pub chat_first: bool,
    #[serde(skip_serializing_if = "std::ops::Not::not")]
    pub birthday: bool,
}

#[derive(Clone, Debug, PartialEq, Serialize)]
pub struct Section {
    pub kind: Kind,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub when: Option<When>,
    pub cards: Vec<Card>,
}

/// "What would you like more of?": up to three pictures and what comes next, per row.
#[derive(Clone, Debug, Default, PartialEq, Serialize)]
pub struct More {
    pub people: Vec<String>,
    pub events: Vec<String>,
    pub spaces: Vec<String>,
    pub posts: Vec<String>,
}

#[derive(Clone, Debug, PartialEq, Serialize)]
pub struct Plan {
    pub greeting: Greeting,
    pub sections: Vec<Section>,
    pub more: More,
    /// To keep (sealed) and hand in next time.
    pub history: History,
}

/// One tapped picture: the catalogue category with the interests it stands for. Kept as both, so
/// finer topics of the same category can be chosen later.
#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Pick {
    pub category: String,
    pub interests: BTreeSet<String>,
}

/// The first visit without an account: public lists, filtered here. The picks are never sent.
#[derive(Clone, Debug, Default, Deserialize)]
#[serde(default)]
pub struct VisitorInput {
    pub now_ms: i64,
    pub picks: Vec<Pick>,
    /// Per picture, the finer topics that may stand below it.
    pub topics: Vec<Pick>,
    pub people: Vec<Person>,
    pub events: Vec<Event>,
    pub spaces: Vec<Space>,
}

#[derive(Clone, Debug, PartialEq, Serialize)]
pub struct VisitorPlan {
    /// The app's interest filter: every chosen interest once.
    pub interests: Vec<String>,
    pub week: Vec<String>,
    pub next_week: Vec<String>,
    pub people: Vec<String>,
    pub spaces: Vec<String>,
    /// Per picture, its finer topics that exist near here, most first; whatever is picked.
    pub topics: BTreeMap<String, Vec<String>>,
}
