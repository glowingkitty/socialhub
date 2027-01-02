//! The first visit without an account. The public lists arrive whole and are narrowed here with
//! the same "any chosen interest" rule as the filter menu, so the picks stay on the device.
use crate::model::{VisitorInput, VisitorPlan};
use crate::plan::{NEAR_KM, WEEK_DAYS};
use crate::time::DAY_MS;
use std::collections::{BTreeMap, BTreeSet};

const MAX_TOPICS: usize = 4;
/// A single topic is no choice.
const MIN_TOPICS: usize = 2;

/// "Crafts: what exactly?": the topics of each picture with an event, person or place near here.
fn topics(input: &VisitorInput) -> BTreeMap<String, Vec<String>> {
    let near = |km: Option<f64>| km.is_some_and(|km| km <= NEAR_KM);
    let mut count: BTreeMap<&String, usize> = BTreeMap::new();
    let events = input
        .events
        .iter()
        .filter(|e| !e.excluded && near(e.distance_km) && e.start_ms > input.now_ms)
        .map(|e| &e.interests);
    let spaces = input
        .spaces
        .iter()
        .filter(|s| !s.excluded && near(s.distance_km))
        .map(|s| &s.interests);
    let people = input
        .people
        .iter()
        .filter(|p| !p.excluded)
        .map(|p| &p.interests);
    for id in events.chain(spaces).chain(people).flatten() {
        *count.entry(id).or_default() += 1;
    }
    input
        .topics
        .iter()
        .filter_map(|t| {
            let mut found: Vec<(usize, &String)> = t
                .interests
                .iter()
                .filter_map(|id| count.get(id).map(|n| (*n, id)))
                .collect();
            found.sort_by(|a, b| b.0.cmp(&a.0).then(a.1.cmp(b.1)));
            let ids: Vec<String> = found
                .into_iter()
                .take(MAX_TOPICS)
                .map(|(_, id)| id.clone())
                .collect();
            (ids.len() >= MIN_TOPICS).then(|| (t.category.clone(), ids))
        })
        .collect()
}

pub fn visitor(input: &VisitorInput) -> VisitorPlan {
    let chosen: BTreeSet<&String> = input.picks.iter().flat_map(|p| &p.interests).collect();
    let common = |tags: &BTreeSet<String>| tags.iter().filter(|t| chosen.contains(t)).count();
    let fits = |tags: &BTreeSet<String>| chosen.is_empty() || common(tags) > 0;
    let near = |km: Option<f64>| km.is_some_and(|km| km <= NEAR_KM);

    let mut events: Vec<_> = input
        .events
        .iter()
        .filter(|e| !e.excluded && near(e.distance_km) && fits(&e.interests))
        .filter(|e| e.start_ms > input.now_ms)
        .collect();
    events.sort_by_key(|e| (e.start_ms, &e.id));
    let between = |from: i64, to: i64, most: usize| {
        events
            .iter()
            .filter(|e| {
                let ahead = e.start_ms - input.now_ms;
                ahead > from * DAY_MS && ahead <= to * DAY_MS
            })
            .take(most)
            .map(|e| e.id.clone())
            .collect::<Vec<_>>()
    };

    let mut people: Vec<_> = input
        .people
        .iter()
        .filter(|p| !p.excluded && fits(&p.interests))
        .collect();
    people.sort_by_key(|p| (std::cmp::Reverse(common(&p.interests)), &p.id));
    let mut spaces: Vec<_> = input
        .spaces
        .iter()
        .filter(|s| !s.excluded && near(s.distance_km) && fits(&s.interests))
        .collect();
    spaces.sort_by(|a, b| {
        (b.open_now.cmp(&a.open_now))
            .then(common(&b.interests).cmp(&common(&a.interests)))
            .then(
                a.distance_km
                    .unwrap_or(f64::MAX)
                    .total_cmp(&b.distance_km.unwrap_or(f64::MAX)),
            )
            .then(a.id.cmp(&b.id))
    });
    VisitorPlan {
        interests: chosen.iter().map(|s| (*s).clone()).collect(),
        week: between(0, WEEK_DAYS, 3),
        next_week: between(WEEK_DAYS, 2 * WEEK_DAYS, 1),
        people: people.iter().take(2).map(|p| p.id.clone()).collect(),
        spaces: spaces.iter().take(2).map(|s| s.id.clone()).collect(),
        topics: topics(input),
    }
}
