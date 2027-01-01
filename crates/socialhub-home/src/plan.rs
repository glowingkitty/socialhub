use crate::catch_up;
use crate::model::*;
use crate::time::{
    day, good_to_call, home_day, is_birthday, minute, slot, weekday, DAY_MS, MINUTE_MS,
};
use std::cmp::Reverse;
use std::collections::{BTreeMap, BTreeSet};

pub const WEEK_DAYS: i64 = 7;
pub const NEAR_KM: f64 = 50.0;
/// "I'm here" opens this long before the start (docs/specs/check-ins.md).
const CHECKIN_EARLY_MS: i64 = 15 * MINUTE_MS;
const POST_DAYS: i64 = 7;
const RETURNED_DAYS: i64 = 3;
const SEE_AGAIN_DAYS: i64 = 30;
/// An event from 17:00 on is "tonight".
const TONIGHT_MIN: i64 = 17 * 60;
const MAX_CHATS: usize = 3;
const MAX_PEOPLE: usize = 4;
const MAX_EVENTS: usize = 2;
const MAX_MORE: usize = 3;
/// A card hidden for good.
/// The largest whole number JavaScript keeps exact: the web reads and writes the history too.
pub const NEVER: i64 = (1 << 53) - 1;

fn person_key(id: &str) -> String {
    format!("person:{id}")
}
fn event_key(id: &str) -> String {
    format!("event:{id}")
}
fn post_key(id: &str) -> String {
    format!("post:{id}")
}

/// "Not now" (until tomorrow) or "Don't suggest again" (for good) on a card.
pub fn hide(history: &mut History, key: &str, now_ms: i64, utc_offset: i32, for_good: bool) {
    let until = if for_good {
        NEVER
    } else {
        home_day(now_ms, utc_offset) + 1
    };
    history.hidden.insert(key.to_owned(), until);
}

struct Planner<'a> {
    input: &'a Input,
    now: i64,
    /// Home's day, which turns at 6:00.
    home_day: i64,
    people: BTreeMap<&'a str, &'a Person>,
    events: Vec<&'a Event>,
    history: History,
    /// Everyone and everything that already has a card.
    used: BTreeSet<String>,
}

pub fn plan(input: &Input) -> Plan {
    Planner::new(input).run()
}

impl<'a> Planner<'a> {
    fn new(input: &'a Input) -> Self {
        let now = input.now_ms;
        let home_day = home_day(now, input.utc_offset);
        let part = match slot(now, input.utc_offset) {
            Slot::Morning => 0,
            Slot::Afternoon => 1,
            Slot::Evening => 2,
        };
        let mut history = input.history.clone();
        let slot_id = home_day * 3 + part;
        if history.slot != slot_id {
            history.previous = std::mem::take(&mut history.current);
            history.slot = slot_id;
            history.since_ms = now;
        }
        history.hidden.retain(|_, until| *until > home_day);
        history.catch_ups.retain(|_, day| home_day - *day < 120);
        Self {
            input,
            now,
            home_day,
            people: input
                .people
                .iter()
                .filter(|p| !p.excluded)
                .map(|p| (p.id.as_str(), p))
                .collect(),
            events: input
                .events
                .iter()
                .filter(|e| !e.excluded && e.end_ms > e.start_ms)
                .collect(),
            history,
            used: BTreeSet::new(),
        }
    }

    fn day(&self, ms: i64) -> i64 {
        day(ms, self.input.utc_offset)
    }
    fn free(&self, key: &str) -> bool {
        !self.used.contains(key) && !self.history.hidden.contains_key(key)
    }
    /// Picks stay for their part of the day; then others come first, if there are others.
    fn freshness(&self, key: &str) -> u8 {
        if self.history.current.contains(key) {
            0
        } else if self.history.previous.contains(key) {
            2
        } else {
            1
        }
    }
    /// The best `most` free ones of a list that is already in order.
    fn pick<T: Copy>(&self, list: Vec<T>, key: impl Fn(T) -> String, most: usize) -> Vec<T> {
        let mut list: Vec<T> = list.into_iter().filter(|x| self.free(&key(*x))).collect();
        list.sort_by_key(|x| self.freshness(&key(*x)));
        list.truncate(most);
        list
    }

    /// People of yours (close or met) who go, as far as the event lets you see it.
    fn known_going(&self, e: &Event) -> Vec<&'a Person> {
        let mut out: Vec<&Person> = e
            .people
            .iter()
            .filter_map(|id| self.people.get(id.as_str()).copied())
            .filter(|p| p.relation != Relation::Other)
            .collect();
        out.sort_by_key(|p| (p.relation, &p.id));
        out.dedup_by_key(|p| &p.id);
        out
    }
    fn common(&self, tags: &BTreeSet<String>) -> usize {
        tags.intersection(&self.input.interests).count()
    }

    fn person_card(&mut self, p: &Person, button: ChatButton) -> Card {
        let key = person_key(&p.id);
        self.used.insert(key.clone());
        self.history.current.insert(key.clone());
        Card {
            key,
            id: p.id.clone(),
            people: vec![],
            event: None,
            chat_button: Some(if p.needs_reply {
                ChatButton::Reply
            } else {
                button
            }),
            chat_first: !good_to_call(self.now, &p.utc_offsets),
            birthday: p
                .birthday
                .is_some_and(|b| is_birthday(b, self.day(self.now))),
        }
    }
    fn event_card(&mut self, e: &Event) -> Card {
        let key = event_key(&e.id);
        self.used.insert(key.clone());
        self.history.current.insert(key.clone());
        Card {
            key,
            id: e.id.clone(),
            people: self.known_going(e).iter().map(|p| p.id.clone()).collect(),
            event: None,
            chat_button: None,
            chat_first: false,
            birthday: false,
        }
    }

    fn going(&self) -> Option<&'a Event> {
        self.events
            .iter()
            .copied()
            .filter(|e| e.going && e.end_ms > self.now && self.free(&event_key(&e.id)))
            .filter(|e| e.start_ms - self.now <= WEEK_DAYS * DAY_MS)
            .min_by_key(|e| (e.start_ms, &e.id))
    }
    fn is_today(&self, e: &Event) -> bool {
        self.day(e.start_ms) <= self.day(self.now)
    }
    fn when(&self, e: &Event) -> When {
        match self.day(e.start_ms) - self.day(self.now) {
            ..=0 if minute(e.start_ms, self.input.utc_offset) >= TONIGHT_MIN => When::Tonight,
            ..=0 => When::Today,
            1 => When::Tomorrow,
            _ => When::Later,
        }
    }
    fn going_section(&mut self) -> Option<Section> {
        let e = self.going()?;
        Some(Section {
            kind: Kind::Going,
            when: Some(self.when(e)),
            cards: vec![self.event_card(e)],
        })
    }
    /// A joined event that is on and not checked in to.
    fn on_now(&self) -> Option<&'a Event> {
        if self.input.checkins_off {
            return None;
        }
        self.events
            .iter()
            .copied()
            .filter(|e| e.going && self.free(&event_key(&e.id)))
            .filter(|e| self.now >= e.start_ms - CHECKIN_EARLY_MS && self.now < e.end_ms)
            .min_by_key(|e| (e.start_ms, &e.id))
    }
    fn on_now_section(&mut self) -> Option<Section> {
        let e = self.on_now()?;
        Some(Section {
            kind: Kind::OnNow,
            when: None,
            cards: vec![self.event_card(e)],
        })
    }
    fn also_going(&mut self, e: Option<&Event>) -> Option<Section> {
        let e = e?;
        let list = self.pick(self.known_going(e), |p| person_key(&p.id), MAX_PEOPLE);
        let cards = self.about_event(list, e);
        section(Kind::AlsoGoing, Some(self.when(e)), cards)
    }
    fn about_event(&mut self, people: Vec<&Person>, e: &Event) -> Vec<Card> {
        people
            .into_iter()
            .map(|p| Card {
                event: Some(e.id.clone()),
                ..self.person_card(p, ChatButton::SayHi)
            })
            .collect()
    }

    /// Those waiting for an answer first, then the newest.
    fn chats(&mut self) -> Option<Section> {
        let mut list: Vec<&Chat> = self
            .input
            .chats
            .iter()
            .filter(|c| !c.excluded && self.free(&format!("chat:{}", c.id)))
            .filter(|c| {
                c.person
                    .as_ref()
                    .is_none_or(|p| self.people.contains_key(p.as_str()))
            })
            .collect();
        list.sort_by_key(|c| (!c.needs_reply, Reverse(c.last_ms), &c.id));
        list.truncate(MAX_CHATS);
        let cards = list
            .into_iter()
            .map(|c| Card {
                key: format!("chat:{}", c.id),
                id: c.id.clone(),
                people: c.person.iter().cloned().collect(),
                event: None,
                chat_button: c.needs_reply.then_some(ChatButton::Reply),
                chat_first: false,
                birthday: false,
            })
            .collect();
        section(Kind::Chats, None, cards)
    }

    fn in_town(&mut self) -> Option<Section> {
        let since = |p: &Person| match p.place {
            Place::InTown => Some(p.arrived_ms.unwrap_or(i64::MIN)),
            Place::Local => p
                .returned_ms
                .filter(|at| self.now - at <= RETURNED_DAYS * DAY_MS),
            Place::Elsewhere => None,
        };
        let mut list: Vec<(&Person, i64)> = self
            .people
            .values()
            .filter(|p| p.relation != Relation::Other)
            .filter_map(|p| Some((*p, since(p)?)))
            .collect();
        list.sort_by_key(|(p, at)| (p.relation, Reverse(*at), &p.id));
        let list = self.pick(list, |(p, _)| person_key(&p.id), MAX_PEOPLE);
        // "since yesterday" only when it is true of everyone shown.
        let days: BTreeSet<Option<i64>> = list
            .iter()
            .map(|(_, at)| (*at != i64::MIN).then(|| self.day(self.now) - self.day(*at)))
            .collect();
        let when = match days.iter().next() {
            Some(Some(0)) if days.len() == 1 => Some(When::Today),
            Some(Some(1)) if days.len() == 1 => Some(When::Yesterday),
            _ => None,
        };
        let cards = list
            .into_iter()
            .map(|(p, _)| self.person_card(p, ChatButton::SayHi))
            .collect();
        section(Kind::InTown, when, cards)
    }

    fn catch_up(&mut self) -> Option<Section> {
        // Nobody in Recent chats is someone you lost touch with.
        let in_chats: BTreeSet<&str> = self
            .input
            .chats
            .iter()
            .filter(|c| !c.excluded && self.now - c.last_ms < catch_up::QUIET_DAYS * DAY_MS)
            .filter_map(|c| c.person.as_deref())
            .collect();
        let input: &'a Input = self.input;
        let today = self.day(self.now);
        let born = self
            .people
            .values()
            .copied()
            .filter(|p| p.relation != Relation::Other && self.free(&person_key(&p.id)))
            .filter(|p| p.birthday.is_some_and(|b| is_birthday(b, today)))
            .min_by_key(|p| (p.relation, &p.id));
        let person = match born {
            Some(p) => p,
            None => catch_up::of_the_day(input, |p| {
                self.free(&person_key(&p.id)) && !in_chats.contains(p.id.as_str())
            })?,
        };
        if born.is_none() {
            self.history
                .catch_ups
                .insert(person.id.clone(), self.home_day);
        }
        let card = self.person_card(person, ChatButton::AskFirst);
        section(Kind::CatchUp, None, vec![card])
    }

    /// Events near you that you have not joined: most of your people first, then shared
    /// interests, then sooner, then nearer.
    fn suggested(&self, fits: impl Fn(&Event) -> bool) -> Vec<&'a Event> {
        let mut list: Vec<(&Event, usize, usize, f64)> = self
            .events
            .iter()
            .filter(|e| !e.going && e.start_ms > self.now && fits(e))
            .filter_map(|e| {
                let km = e.distance_km.filter(|km| *km <= NEAR_KM)?;
                Some((*e, self.known_going(e).len(), self.common(&e.interests), km))
            })
            .collect();
        list.sort_by(|a, b| {
            (b.1, b.2)
                .cmp(&(a.1, a.2))
                .then(a.0.start_ms.cmp(&b.0.start_ms))
                .then(a.3.total_cmp(&b.3))
                .then(a.0.id.cmp(&b.0.id))
        });
        list.into_iter().map(|(e, ..)| e).collect()
    }
    fn events_section(
        &mut self,
        kind: Kind,
        fits: impl Fn(&Event) -> bool,
        most: usize,
    ) -> Option<Section> {
        let mut list = self.pick(self.suggested(fits), |e| event_key(&e.id), most);
        list.sort_by_key(|e| (e.start_ms, &e.id));
        let cards = list.into_iter().map(|e| self.event_card(e)).collect();
        section(kind, None, cards)
    }
    fn week(&mut self) -> Option<Section> {
        let now = self.now;
        self.events_section(
            Kind::Week,
            |e| e.start_ms - now <= WEEK_DAYS * DAY_MS,
            MAX_EVENTS,
        )
    }
    /// What you joined for tomorrow, then suggestions; without any, the week.
    fn tomorrow(&mut self) -> Option<Section> {
        let offset = self.input.utc_offset;
        let tomorrow = self.home_day + 1;
        let fits = |e: &Event| home_day(e.start_ms, offset) == tomorrow;
        let mut joined: Vec<&Event> = self
            .events
            .iter()
            .copied()
            .filter(|e| e.going && fits(e) && self.free(&event_key(&e.id)))
            .collect();
        joined.sort_by_key(|e| (e.start_ms, &e.id));
        joined.truncate(MAX_EVENTS);
        let left = MAX_EVENTS - joined.len();
        let mut cards: Vec<Card> = joined.into_iter().map(|e| self.event_card(e)).collect();
        if let Some(more) = self.events_section(Kind::Tomorrow, fits, left) {
            cards.extend(more.cards);
        }
        section(Kind::Tomorrow, None, cards).or_else(|| self.week())
    }

    fn friends(&mut self, close_only: bool) -> Option<Section> {
        let today = self.day(self.now);
        let mut list: Vec<(&Post, Relation)> = self
            .input
            .posts
            .iter()
            .filter(|p| !p.excluded && p.at_ms <= self.now)
            .filter(|p| self.now - p.at_ms <= POST_DAYS * DAY_MS)
            // One that was opened from Home stays until the next part of the day.
            .filter(|p| !p.seen || self.history.current.contains(&post_key(&p.id)))
            .filter_map(|p| Some((p, self.people.get(p.author.as_str())?.relation)))
            .filter(|(p, r)| *r != Relation::Other && self.free(&person_key(&p.author)))
            .filter(|(p, _)| self.free(&post_key(&p.id)))
            // On their birthday the person gets the card, not their post.
            .filter(|(p, _)| {
                let birthday = self.people[p.author.as_str()].birthday;
                !birthday.is_some_and(|b| is_birthday(b, today))
            })
            .collect();
        list.sort_by_key(|(p, r)| (*r, Reverse(p.at_ms), &p.id));
        // A close friend's post that came in since these picks were made is shown at once.
        let since = self.history.since_ms;
        list.sort_by_key(|(p, r)| {
            if *r == Relation::Close && p.at_ms > since {
                0
            } else {
                1 + self.freshness(&post_key(&p.id))
            }
        });
        if close_only && list.iter().any(|(_, r)| *r == Relation::Close) {
            list.retain(|(_, r)| *r == Relation::Close);
        }
        let (post, relation) = *list.first()?;
        let key = post_key(&post.id);
        self.used.insert(key.clone());
        self.used.insert(person_key(&post.author));
        self.history.current.insert(key.clone());
        let kind = if relation == Relation::Close {
            Kind::CloseFriends
        } else {
            Kind::Friends
        };
        section(
            kind,
            None,
            vec![Card {
                key,
                id: post.id.clone(),
                people: vec![post.author.clone()],
                event: None,
                chat_button: None,
                chat_first: false,
                birthday: false,
            }],
        )
    }

    /// The event of yesterday where you met the most people.
    fn met_yesterday(&self) -> Option<(&'a Event, Vec<&'a Person>)> {
        self.events
            .iter()
            .copied()
            .filter(|e| home_day(e.end_ms, self.input.utc_offset) + 1 == self.home_day)
            .map(|e| {
                let mut met: Vec<&Person> = self
                    .people
                    .values()
                    .copied()
                    .filter(|p| p.relation != Relation::Other)
                    .filter(|p| p.met_event.as_deref() == Some(e.id.as_str()))
                    .collect();
                met.sort_by_key(|p| (p.relation, Reverse(self.common(&p.interests)), &p.id));
                (e, met)
            })
            .filter(|(_, met)| !met.is_empty())
            .max_by_key(|(e, met)| (met.len(), Reverse(&e.id)))
    }

    fn code(kind: Kind) -> Option<Section> {
        Some(Section {
            kind,
            when: None,
            cards: vec![],
        })
    }

    fn here_now(&mut self, at: &Checkin) -> Option<Section> {
        let mut list: Vec<&Person> = at
            .here
            .iter()
            .filter_map(|id| self.people.get(id.as_str()).copied())
            .collect();
        list.sort_by_key(|p| (p.relation, Reverse(self.common(&p.interests)), &p.id));
        let list: Vec<&Person> = list
            .into_iter()
            .filter(|p| self.free(&person_key(&p.id)))
            .take(MAX_PEOPLE)
            .collect();
        let cards = list
            .into_iter()
            .map(|p| Card {
                event: Some(at.event.clone()),
                ..self.person_card(p, ChatButton::SayHi)
            })
            .collect();
        section(Kind::HereNow, None, cards)
    }

    fn run(mut self) -> Plan {
        let input = self.input;
        let part = slot(self.now, input.utc_offset);
        let weekday = weekday(self.home_day);
        let nobody = !self.people.values().any(|p| p.relation != Relation::Other)
            && !input.chats.iter().any(|c| !c.excluded);
        let checkin = input.checkin.as_ref().filter(|c| c.ends_ms > self.now);
        let mut movable = true;

        let (greeting, sections) = if let Some(at) = checkin {
            movable = false;
            self.used.insert(event_key(&at.event));
            let here = self.here_now(at);
            let (ends, today) = (at.ends_ms, self.home_day);
            let offset = input.utc_offset;
            let after = self.events_section(
                Kind::AfterThis,
                |e| e.start_ms >= ends - 60 * MINUTE_MS && home_day(e.start_ms, offset) == today,
                1,
            );
            let chats = self.chats();
            (
                Greeting::AtEvent {
                    event: at.event.clone(),
                },
                vec![here, Self::code(Kind::MyCode), after, chats],
            )
        } else if nobody {
            movable = false;
            let now = self.on_now_section();
            let going = self.going_section();
            let week = self.week();
            (
                Greeting::GoodToSeeYou,
                vec![
                    now,
                    Self::code(Kind::MyCode),
                    going,
                    week,
                    Self::code(Kind::BringPeople),
                ],
            )
        } else if let Some((event, met)) = self.met_yesterday() {
            let now = self.on_now_section();
            let first = self.pick(met.clone(), |p| person_key(&p.id), 1);
            let first = self.about_event(first, event);
            let rest = self.pick(met.clone(), |p| person_key(&p.id), 2);
            let rest = self.about_event(rest, event);
            // What you joined for today is never left out.
            let today = self
                .going()
                .filter(|e| self.is_today(e))
                .and_then(|_| self.going_section());
            let chats = self.chats();
            let ids: BTreeSet<&str> = met.iter().map(|p| p.id.as_str()).collect();
            let by = self.now + SEE_AGAIN_DAYS * DAY_MS;
            let again = self.events_section(
                Kind::SeeAgain,
                |e| e.start_ms <= by && e.people.iter().any(|p| ids.contains(p.as_str())),
                MAX_EVENTS,
            );
            let post = self.friends(false);
            (
                Greeting::MetYesterday {
                    event: event.id.clone(),
                    count: met.len(),
                },
                vec![
                    now,
                    section(Kind::SayMore, None, first),
                    today,
                    section(Kind::StayInTouch, None, rest),
                    chats,
                    again,
                    post,
                ],
            )
        } else {
            let on = self.on_now();
            let plans = on.is_some() || self.going().is_some_and(|e| self.is_today(e));
            if !plans {
                let going = self.going_section();
                let chats = self.chats();
                let town = self.in_town();
                let person = self.catch_up();
                let week = self.week();
                let post = self.friends(false);
                (
                    Greeting::Day { weekday },
                    vec![going, chats, town, person, week, post],
                )
            } else {
                let now = self.on_now_section();
                let today = self.going().filter(|e| self.is_today(e));
                match part {
                    Slot::Morning => {
                        let going = today.and_then(|_| self.going_section());
                        let chats = self.chats();
                        let town = self.in_town();
                        let week = self.week();
                        let post = self.friends(false);
                        (
                            Greeting::GoodMorning,
                            vec![now, going, chats, town, week, post],
                        )
                    }
                    Slot::Afternoon => {
                        let too = self.also_going(on.or(today));
                        // Without company the event itself still leads.
                        let going = if too.is_none() {
                            today.and_then(|_| self.going_section())
                        } else {
                            None
                        };
                        let person = self.catch_up();
                        let post = self.friends(true);
                        let chats = self.chats();
                        let week = self.week();
                        (
                            Greeting::PartOfDay {
                                weekday,
                                slot: part,
                            },
                            vec![now, too, going, person, post, chats, week],
                        )
                    }
                    Slot::Evening => {
                        let going = today.and_then(|_| self.going_section());
                        let too = self.also_going(on.or(today));
                        let chats = self.chats();
                        let tomorrow = self.tomorrow();
                        let post = self.friends(false);
                        (
                            Greeting::PartOfDay {
                                weekday,
                                slot: part,
                            },
                            vec![now, going, too, chats, tomorrow, post],
                        )
                    }
                }
            }
        };
        let mut sections: Vec<Section> = sections.into_iter().flatten().collect();
        if movable {
            sections = self.birthday_added(sections);
            sections = lift(sections);
        }
        Plan {
            greeting,
            sections,
            more: self.more(),
            history: self.history,
        }
    }

    /// A birthday shows in every part of the day, also in those without Catch up.
    fn birthday_added(&mut self, mut sections: Vec<Section>) -> Vec<Section> {
        let today = self.day(self.now);
        let waiting = self.people.values().any(|p| {
            p.relation != Relation::Other
                && self.free(&person_key(&p.id))
                && p.birthday.is_some_and(|b| is_birthday(b, today))
        });
        if waiting && !sections.iter().any(|s| s.kind == Kind::CatchUp) {
            sections.extend(self.catch_up());
        }
        sections
    }

    fn more(&self) -> More {
        let mut people: Vec<&Person> = self
            .people
            .values()
            .copied()
            .filter(|p| p.relation == Relation::Other && self.free(&person_key(&p.id)))
            .collect();
        people.sort_by_key(|p| (Reverse(self.common(&p.interests)), &p.id));
        let mut spaces: Vec<&Space> = self.input.spaces.iter().filter(|s| !s.excluded).collect();
        spaces.sort_by(|a, b| {
            b.open_now
                .cmp(&a.open_now)
                .then(self.common(&b.interests).cmp(&self.common(&a.interests)))
                .then(
                    a.distance_km
                        .unwrap_or(f64::MAX)
                        .total_cmp(&b.distance_km.unwrap_or(f64::MAX)),
                )
                .then(a.id.cmp(&b.id))
        });
        let mut posts: Vec<&Post> = self
            .input
            .posts
            .iter()
            .filter(|p| !p.excluded && !p.seen && self.free(&post_key(&p.id)))
            .filter(|p| self.people.contains_key(p.author.as_str()))
            .collect();
        posts.sort_by_key(|p| (Reverse(p.at_ms), &p.id));
        let mut authors = BTreeSet::new();
        posts.retain(|p| authors.insert(&p.author));
        let first = |ids: Vec<&String>| ids.into_iter().take(MAX_MORE).cloned().collect();
        More {
            people: first(people.iter().map(|p| &p.id).collect()),
            events: first(
                self.suggested(|_| true)
                    .iter()
                    .filter(|e| self.free(&event_key(&e.id)))
                    .map(|e| &e.id)
                    .collect(),
            ),
            spaces: first(spaces.iter().map(|s| &s.id).collect()),
            posts: first(posts.iter().map(|p| &p.id).collect()),
        }
    }
}

fn section(kind: Kind, when: Option<When>, cards: Vec<Card>) -> Option<Section> {
    (!cards.is_empty()).then_some(Section { kind, when, cards })
}

/// An answer you owe and a birthday are never below the third place.
fn lift(sections: Vec<Section>) -> Vec<Section> {
    let urgent = |s: &Section| match s.kind {
        Kind::Chats => s.cards.iter().any(|c| c.chat_button.is_some()),
        _ => s.cards.iter().any(|c| c.birthday),
    };
    if !sections.iter().skip(3).any(urgent) {
        return sections;
    }
    let many = sections.iter().filter(|s| urgent(s)).count();
    let mut room = 3usize.saturating_sub(many);
    let (mut top, mut rest) = (vec![], vec![]);
    for s in sections {
        if urgent(&s) {
            top.push(s);
        } else if room > 0 {
            room -= 1;
            top.push(s);
        } else {
            rest.push(s);
        }
    }
    top.extend(rest);
    top
}
