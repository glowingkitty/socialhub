//! List grouping shared by every client (port of the web demo's `list-groups.ts`).
//!
//! People, Posts, Events and Spaces group by place, nearest city first; People and Posts split
//! each city by relationship ("Close friends nearby" · Berlin, "People you've met nearby" ·
//! Berlin, then the next city outward). Posts can also group by age, events by how soon they
//! start, chats by recency. Pure functions over indices: no I/O, safe for WASM and watchOS.

/// Fixture city table (same as the web demo's `KNOWN_CITIES`): name → (latitude, longitude).
pub const KNOWN_CITIES: &[(&str, f64, f64)] = &[
    ("aarhus", 56.1629, 10.2039),
    ("berlin", 52.52, 13.405),
    ("bremen", 53.0793, 8.8017),
    ("cologne", 50.9375, 6.9603),
    ("copenhagen", 55.6761, 12.5683),
    ("dresden", 51.0504, 13.7373),
    ("hamburg", 53.5511, 9.9937),
    ("hannover", 52.3759, 9.732),
    ("leipzig", 51.3397, 12.3731),
    ("lisbon", 38.7223, -9.1393),
    ("munich", 48.1351, 11.582),
    ("porto", 41.1579, -8.6291),
    ("potsdam", 52.3906, 13.0645),
];

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Point {
    pub latitude: f64,
    pub longitude: f64,
}

/// Which list is being grouped; selects the heading wording.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ListSection {
    People,
    Posts,
    Events,
    Spaces,
}

/// Relationship of the item's person to the viewer.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum Tier {
    You,
    Close,
    Met,
}

/// Where an item is: a city name and/or a point (the city is derived from the point).
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Placed {
    pub city: Option<String>,
    pub point: Option<Point>,
}

#[derive(Clone, Debug, PartialEq)]
pub struct Group {
    pub key: String,
    /// Small line above the title ("Close friends nearby"); `None` for plain headings.
    pub kicker: Option<String>,
    /// Large heading ("Berlin", "Today"); `None` for a flat list without headings.
    pub title: Option<String>,
    pub city: Option<String>,
    pub distance_km: Option<u32>,
    /// Indices into the caller's item slice, in display order.
    pub items: Vec<usize>,
}

pub fn distance_km(a: Point, b: Point) -> f64 {
    let r = std::f64::consts::PI / 180.0;
    let d_lat = (b.latitude - a.latitude) * r;
    let d_lon = (b.longitude - a.longitude) * r;
    let h = (d_lat / 2.0).sin().powi(2)
        + (a.latitude * r).cos() * (b.latitude * r).cos() * (d_lon / 2.0).sin().powi(2);
    2.0 * 6371.0 * h.sqrt().asin()
}

fn normalize(value: &str) -> String {
    value.split(',').next().unwrap_or("").trim().to_lowercase()
}

/// Title case like the web (`berlin` → `Berlin`, `bad-homburg` → `Bad-Homburg`).
fn title_case(key: &str) -> String {
    let mut out = String::with_capacity(key.len());
    let mut start = true;
    for c in key.chars() {
        if start {
            out.extend(c.to_uppercase());
        } else {
            out.push(c);
        }
        start = c == ' ' || c == '-';
    }
    out
}

pub fn known_city(label: &str) -> Option<Point> {
    let key = normalize(label);
    KNOWN_CITIES
        .iter()
        .find(|(name, _, _)| *name == key)
        .map(|&(_, latitude, longitude)| Point {
            latitude,
            longitude,
        })
}

/// The fixture city a point belongs to (nearest known city within `max_km`).
pub fn city_near(point: Point, max_km: f64) -> Option<String> {
    KNOWN_CITIES
        .iter()
        .map(|&(name, latitude, longitude)| {
            (
                name,
                distance_km(
                    point,
                    Point {
                        latitude,
                        longitude,
                    },
                ),
            )
        })
        .filter(|(_, km)| *km <= max_km)
        .min_by(|a, b| a.1.total_cmp(&b.1))
        .map(|(name, _)| title_case(name))
}

fn noun(section: ListSection) -> &'static str {
    match section {
        ListSection::People => "People",
        ListSection::Posts => "Posts",
        ListSection::Events => "Events",
        ListSection::Spaces => "Spaces",
    }
}

fn tier_kicker(section: ListSection, tier: Tier, nearby: bool) -> &'static str {
    match (section, tier, nearby) {
        (ListSection::Posts, Tier::You, _) => "Your posts",
        (ListSection::Posts, Tier::Close, true) => "Posts from close friends nearby",
        (ListSection::Posts, Tier::Close, false) => "Posts from close friends around",
        (ListSection::Posts, Tier::Met, true) => "Posts from people you've met nearby",
        (ListSection::Posts, Tier::Met, false) => "Posts from people you've met around",
        (_, Tier::You, _) => "You",
        (_, Tier::Close, true) => "Close friends nearby",
        (_, Tier::Close, false) => "Close friends around",
        (_, Tier::Met, true) => "People you've met nearby",
        (_, Tier::Met, false) => "People you've met around",
    }
}

/// Group by city, nearest first: the current city (`here`), then the other cities by distance
/// from it (cities without a known position after those, A–Z). Items without a place go into
/// trailing groups named by `unplaced` in first-seen order. With `tiers`, People and Posts
/// split each city by relationship (empty tiers are left out).
pub fn group_by_place(
    section: ListSection,
    places: &[Placed],
    here: &str,
    unplaced: &dyn Fn(usize) -> String,
    tiers: Option<&[Tier]>,
) -> Vec<Group> {
    let origin = known_city(here);
    let here_key = normalize(here);
    let mut cities: Vec<Group> = vec![];
    let mut rest: Vec<Group> = vec![];
    for (index, place) in places.iter().enumerate() {
        let city = place
            .city
            .as_deref()
            .map(|c| c.split(',').next().unwrap_or("").trim().to_string())
            .filter(|c| !c.is_empty())
            .or_else(|| place.point.and_then(|p| city_near(p, 30.0)));
        let Some(city) = city else {
            let label = unplaced(index);
            match rest.iter_mut().find(|g| g.title.as_deref() == Some(&label)) {
                Some(group) => group.items.push(index),
                None => rest.push(Group {
                    key: format!("other:{label}"),
                    kicker: None,
                    title: Some(label),
                    city: None,
                    distance_km: None,
                    items: vec![index],
                }),
            }
            continue;
        };
        let key = normalize(&city);
        match cities.iter_mut().find(|g| g.key == format!("city:{key}")) {
            Some(group) => group.items.push(index),
            None => {
                let centre = known_city(&city).or(place.point);
                let distance = if key == here_key {
                    Some(0)
                } else {
                    origin
                        .zip(centre)
                        .map(|(a, b)| distance_km(a, b).round() as u32)
                };
                cities.push(Group {
                    key: format!("city:{key}"),
                    kicker: None,
                    title: Some(city),
                    city: None,
                    distance_km: distance,
                    items: vec![index],
                });
            }
        }
    }
    cities.sort_by(|a, b| {
        a.distance_km
            .unwrap_or(u32::MAX)
            .cmp(&b.distance_km.unwrap_or(u32::MAX))
            .then_with(|| a.title.cmp(&b.title))
    });
    for g in &mut cities {
        g.city = g.title.clone();
    }
    let split_by_tier = matches!(section, ListSection::People | ListSection::Posts);
    let mut out = vec![];
    match tiers.filter(|_| split_by_tier) {
        Some(tiers) => {
            for group in cities {
                for tier in [Tier::You, Tier::Close, Tier::Met] {
                    let items: Vec<usize> = group
                        .items
                        .iter()
                        .copied()
                        .filter(|&i| tiers.get(i) == Some(&tier))
                        .collect();
                    if items.is_empty() {
                        continue;
                    }
                    let nearby = group.distance_km == Some(0);
                    out.push(Group {
                        key: format!("{}:{tier:?}", group.key).to_lowercase(),
                        kicker: Some(tier_kicker(section, tier, nearby).into()),
                        items,
                        ..group.clone()
                    });
                }
            }
        }
        None => {
            for mut group in cities {
                let near = if group.distance_km == Some(0) {
                    "nearby"
                } else {
                    "around"
                };
                group.kicker = Some(format!("{} {near}", noun(section)));
                out.push(group);
            }
        }
    }
    out.extend(rest);
    out
}

const DAY: i64 = 86_400;

/// Unix seconds → day number in UTC (the clients pass local offsets through `offset_s`).
fn day_of(unix_s: i64, offset_s: i64) -> i64 {
    (unix_s + offset_s).div_euclid(DAY)
}

fn bucketed(order: &[&str], dated: Vec<(usize, &'static str)>) -> Vec<Group> {
    let mut out: Vec<Group> = order
        .iter()
        .map(|label| Group {
            key: format!("time:{label}"),
            kicker: None,
            title: Some((*label).into()),
            city: None,
            distance_km: None,
            items: vec![],
        })
        .collect();
    for (index, label) in dated {
        if let Some(group) = out.iter_mut().find(|g| g.title.as_deref() == Some(label)) {
            group.items.push(index);
        }
    }
    out.retain(|g| !g.items.is_empty());
    out
}

/// Posts, newest first: Today, This week (the last seven days), Earlier.
pub fn group_by_newest(times: &[Option<i64>], now_s: i64, offset_s: i64) -> Vec<Group> {
    let today = day_of(now_s, offset_s);
    let mut order: Vec<usize> = (0..times.len()).collect();
    order.sort_by_key(|&i| std::cmp::Reverse(times[i].unwrap_or(i64::MIN)));
    let dated = order
        .into_iter()
        .map(|i| {
            let label = match times[i].map(|t| day_of(t, offset_s)) {
                Some(d) if d >= today => "Today",
                Some(d) if d >= today - 6 => "This week",
                _ => "Earlier",
            };
            (i, label)
        })
        .collect();
    bucketed(&["Today", "This week", "Earlier"], dated)
}

/// Events, soonest first: Today, This week, This weekend, Next week, Later.
pub fn group_by_upcoming(times: &[Option<i64>], now_s: i64, offset_s: i64) -> Vec<Group> {
    let today = day_of(now_s, offset_s);
    // 1970-01-01 was a Thursday: Monday-based weekday is (day + 3) % 7.
    let weekday = (today + 3).rem_euclid(7);
    let saturday = today + (5 - weekday.min(5));
    let next_monday = today + (7 - weekday);
    let mut order: Vec<usize> = (0..times.len()).collect();
    order.sort_by_key(|&i| times[i].unwrap_or(i64::MAX));
    let dated = order
        .into_iter()
        .map(|i| {
            let d = times[i].map(|t| day_of(t, offset_s)).unwrap_or(i64::MAX);
            let label = if d < today + 1 {
                "Today"
            } else if d < saturday {
                "This week"
            } else if d < next_monday {
                "This weekend"
            } else if d < next_monday + 7 {
                "Next week"
            } else {
                "Later"
            };
            (i, label)
        })
        .collect();
    bucketed(
        &["Today", "This week", "This weekend", "Next week", "Later"],
        dated,
    )
}

/// Chats by last activity, like the web: the past week, then the last month (a nudge to
/// follow up), then older ones.
pub fn group_chats(times: &[Option<i64>], now_s: i64) -> Vec<Group> {
    let mut order: Vec<usize> = (0..times.len()).collect();
    order.sort_by_key(|&i| std::cmp::Reverse(times[i].unwrap_or(i64::MIN)));
    let dated = order
        .into_iter()
        .map(|i| {
            let age = now_s - times[i].unwrap_or(i64::MIN / 2);
            let label = if age <= 7 * DAY {
                "Recent chats from the past week"
            } else if age <= 31 * DAY {
                "Chats from the last month. Maybe a good idea to follow up?"
            } else {
                "Older chats"
            };
            (i, label)
        })
        .collect();
    bucketed(
        &[
            "Recent chats from the past week",
            "Chats from the last month. Maybe a good idea to follow up?",
            "Older chats",
        ],
        dated,
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    fn at(city: &str) -> Placed {
        Placed {
            city: Some(city.into()),
            point: None,
        }
    }

    #[test]
    fn people_split_by_city_then_tier() {
        let places = [
            at("Leipzig"),
            at("Berlin"),
            at("Potsdam"),
            at("Berlin"),
            Placed::default(),
        ];
        let tiers = [Tier::Met, Tier::Met, Tier::Close, Tier::Close, Tier::Met];
        let groups = group_by_place(
            ListSection::People,
            &places,
            "Berlin",
            &|_| "Location not shared".into(),
            Some(&tiers),
        );
        let headings: Vec<_> = groups
            .iter()
            .map(|g| {
                format!(
                    "{} · {}",
                    g.kicker.clone().unwrap_or_default(),
                    g.title.clone().unwrap_or_default()
                )
            })
            .collect();
        assert_eq!(
            headings,
            [
                "Close friends nearby · Berlin",
                "People you've met nearby · Berlin",
                "Close friends around · Potsdam",
                "People you've met around · Leipzig",
                " · Location not shared"
            ]
        );
        assert_eq!(groups[0].items, [3]);
        assert_eq!(groups[2].distance_km, Some(27));
    }

    #[test]
    fn points_resolve_to_nearby_cities() {
        let p = Point {
            latitude: 52.50,
            longitude: 13.42,
        };
        assert_eq!(city_near(p, 30.0).as_deref(), Some("Berlin"));
        let places = [Placed {
            city: None,
            point: Some(p),
        }];
        let groups = group_by_place(
            ListSection::Events,
            &places,
            "Berlin",
            &|_| "x".into(),
            None,
        );
        assert_eq!(groups[0].kicker.as_deref(), Some("Events nearby"));
    }

    #[test]
    fn time_buckets() {
        // 2026-10-23 is a Friday.
        let now = 1_792_756_800; // 2026-10-23T12:00:00Z
        let posts = group_by_newest(
            &[Some(now - 60), Some(now - 3 * DAY), Some(now - 30 * DAY)],
            now,
            0,
        );
        let titles: Vec<_> = posts.iter().map(|g| g.title.clone().unwrap()).collect();
        assert_eq!(titles, ["Today", "This week", "Earlier"]);
        let events = group_by_upcoming(
            &[
                Some(now + 3600),
                Some(now + DAY),
                Some(now + 3 * DAY),
                Some(now + 11 * DAY),
                None,
            ],
            now,
            0,
        );
        let titles: Vec<_> = events.iter().map(|g| g.title.clone().unwrap()).collect();
        assert_eq!(titles, ["Today", "This weekend", "Next week", "Later"]);
        assert_eq!(events[1].items, [1]);
    }
}
