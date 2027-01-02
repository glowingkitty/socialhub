//! Who to catch up with: the one order for Home and the reminder (Marco, 1 Jan 2027): close
//! friends first, then people met in person, then other contacts; the longest quiet first.
use crate::model::{Input, Mark, Person};
use crate::time::{home_day, DAY_MS};

pub const QUIET_DAYS: i64 = 14;
/// After a reminder the same person rests this long.
pub const COOLDOWN_DAYS: i64 = 28;
/// Home suggests someone again after this many days, sooner only when nobody else is left.
pub const REPEAT_DAYS: i64 = 14;

fn allowed(mark: Option<&Mark>, now_s: i64) -> bool {
    let Some(m) = mark else { return true };
    !m.never
        && m.skip_until.is_none_or(|at| at <= now_s)
        && m.nudged_at
            .is_none_or(|at| now_s - at >= COOLDOWN_DAYS * 86_400)
}

fn quiet_since(p: &Person) -> Option<i64> {
    p.last_talk_ms.max(p.met_ms)
}

/// Everyone who may be suggested at `now_ms`, best first.
pub fn ranked(input: &Input) -> Vec<&Person> {
    let now = input.now_ms;
    let mut out: Vec<(&Person, i64)> = input
        .people
        .iter()
        .filter(|p| !p.excluded && allowed(input.marks.get(&p.id), now / 1000))
        .filter_map(|p| Some((p, quiet_since(p)?)))
        .filter(|(_, since)| now - since >= QUIET_DAYS * DAY_MS)
        .collect();
    out.sort_by(|(a, x), (b, y)| (a.relation, x, &a.id).cmp(&(b.relation, y, &b.id)));
    out.into_iter().map(|(p, _)| p).collect()
}

/// Home's person of the day. A reminder booked for or shown today decides; otherwise today's
/// earlier pick stays, then the best one Home has not suggested lately.
pub fn of_the_day(input: &Input, free: impl Fn(&Person) -> bool) -> Option<&Person> {
    let today = home_day(input.now_ms, input.utc_offset);
    let on_today = |ms: i64| home_day(ms, input.utc_offset) == today;
    let usable = |p: &&Person| !p.excluded && free(p);
    let reminded = input
        .people
        .iter()
        .filter(usable)
        .filter(|p| !input.marks.get(&p.id).is_some_and(|m| m.never))
        .find(|p| {
            input
                .booked
                .iter()
                .any(|b| b.person == p.id && on_today(b.at_ms))
                || input.marks.get(&p.id).is_some_and(|m| {
                    m.nudged_at.is_some_and(|at| on_today(at * 1000))
                        && m.skip_until.is_none_or(|at| at * 1000 <= input.now_ms)
                })
        });
    if reminded.is_some() {
        return reminded;
    }
    let all: Vec<&Person> = ranked(input).into_iter().filter(usable).collect();
    let shown = |p: &Person| input.history.catch_ups.get(&p.id).copied();
    all.iter()
        .find(|p| shown(p) == Some(today))
        .or_else(|| {
            all.iter()
                .find(|p| shown(p).is_none_or(|day| today - day >= REPEAT_DAYS))
        })
        .or_else(|| all.iter().min_by_key(|p| shown(p)))
        .copied()
}
