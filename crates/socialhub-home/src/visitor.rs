//! The first visit without an account. The public lists arrive whole and are narrowed here with
//! the same "any chosen interest" rule as the filter menu, so the picks stay on the device.
use crate::model::{VisitorInput, VisitorPlan};
use crate::plan::{NEAR_KM, WEEK_DAYS};
use crate::time::DAY_MS;
use std::collections::BTreeSet;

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
    }
}
