//! Every state of Home on a fixed clock: Monday 28 December 2026, Berlin (UTC+1). People and
//! places are made up.
use socialhub_home::{hide, model::*, plan, time, visitor};
use std::collections::{BTreeMap, BTreeSet};

const MIN: i64 = 60_000;
const DAY: i64 = 86_400_000;
const BERLIN: i32 = 60;
/// 28 December 2026, 00:00 in Berlin.
const MONDAY: i64 = 20_815 * DAY - 60 * MIN;

fn at(day: i64, hour: i64, minute: i64) -> i64 {
    MONDAY + day * DAY + (hour * 60 + minute) * MIN
}
fn tags(list: &[&str]) -> BTreeSet<String> {
    list.iter().map(|s| s.to_string()).collect()
}
fn person(id: &str, relation: Relation) -> Person {
    Person {
        id: id.into(),
        relation,
        utc_offsets: vec![BERLIN],
        last_talk_ms: Some(at(-1, 12, 0)),
        ..Default::default()
    }
}
fn event(id: &str, start: i64, hours: i64, people: &[&str]) -> Event {
    Event {
        id: id.into(),
        start_ms: start,
        end_ms: start + hours * 60 * MIN,
        people: people.iter().map(|s| s.to_string()).collect(),
        distance_km: Some(3.0),
        ..Default::default()
    }
}
fn chat(id: &str, last: i64, needs_reply: bool) -> Chat {
    Chat {
        id: format!("c-{id}"),
        person: Some(id.into()),
        last_ms: last,
        needs_reply,
        excluded: false,
    }
}
fn post(id: &str, author: &str, at_ms: i64) -> Post {
    Post {
        id: id.into(),
        author: author.into(),
        at_ms,
        ..Default::default()
    }
}

/// The week of the boards.
fn week(now: i64) -> Input {
    let town = |id: &str| Person {
        place: Place::InTown,
        arrived_ms: Some(at(-1, 15, 0)),
        ..person(id, Relation::Met)
    };
    Input {
        now_ms: now,
        utc_offset: BERLIN,
        interests: tags(&["board_games", "crafts"]),
        people: vec![
            Person {
                last_talk_ms: Some(at(-35, 12, 0)),
                ..person("lena", Relation::Close)
            },
            person("jonas", Relation::Close),
            person("cleo", Relation::Met),
            person("milo", Relation::Met),
            town("sofia"),
            town("amina"),
            Person {
                last_talk_ms: Some(at(-60, 12, 0)),
                ..person("ben", Relation::Met)
            },
            Person {
                last_talk_ms: None,
                interests: tags(&["crafts"]),
                ..person("ravi", Relation::Other)
            },
        ],
        chats: vec![
            chat("cleo", at(-1, 18, 0), false),
            chat("jonas", at(-4, 18, 0), true),
            chat("milo", at(-2, 18, 0), false),
            chat("sofia", at(-3, 18, 0), false),
        ],
        events: vec![
            Event {
                going: true,
                ..event("crafting", at(0, 19, 0), 3, &["cleo", "sofia"])
            },
            event("dinner", at(1, 19, 30), 3, &["amina", "cleo"]),
            event("games", at(1, 19, 0), 3, &["lena", "milo"]),
            event("potluck", at(3, 20, 0), 5, &["cleo"]),
            event("walk", at(2, 11, 0), 2, &[]),
            event("rehearsal", at(12, 18, 0), 2, &["cleo"]),
        ],
        posts: vec![
            post("kickflip", "milo", at(0, 5, 0)),
            post("lamp", "lena", at(-1, 9, 0)),
            post("playing", "sofia", at(-1, 10, 0)),
        ],
        ..Default::default()
    }
}
fn kinds(plan: &Plan) -> Vec<Kind> {
    plan.sections.iter().map(|s| s.kind).collect()
}
fn ids(plan: &Plan, kind: Kind) -> Vec<&str> {
    plan.sections
        .iter()
        .filter(|s| s.kind == kind)
        .flat_map(|s| &s.cards)
        .map(|c| c.id.as_str())
        .collect()
}
fn next(input: &Input, previous: &Plan, now: i64) -> Plan {
    let mut input = input.clone();
    input.now_ms = now;
    input.history = previous.history.clone();
    plan(&input)
}

#[test]
fn the_clock() {
    assert_eq!(time::date(time::day(at(0, 0, 0), BERLIN)), (2026, 12, 28));
    assert_eq!(time::weekday(time::day(at(0, 12, 0), BERLIN)), 0);
    assert_eq!(time::slot(at(0, 5, 59), BERLIN), Slot::Evening);
    assert_eq!(time::slot(at(0, 6, 0), BERLIN), Slot::Morning);
    assert_eq!(time::slot(at(0, 12, 0), BERLIN), Slot::Afternoon);
    assert_eq!(time::slot(at(0, 18, 0), BERLIN), Slot::Evening);
    assert_eq!(
        time::home_day(at(1, 2, 0), BERLIN),
        time::day(at(0, 12, 0), BERLIN)
    );
    let leap = Birthday { m: 2, d: 29 };
    let feb = |y: i64| (0..).find(|d| time::date(*d) == (y, 2, 28)).unwrap();
    assert!(time::is_birthday(leap, feb(2027)));
    assert!(!time::is_birthday(leap, feb(2028)));
    assert!(time::is_birthday(leap, feb(2028) + 1));
}

#[test]
fn morning() {
    let p = plan(&week(at(0, 8, 0)));
    assert_eq!(p.greeting, Greeting::GoodMorning);
    assert_eq!(
        kinds(&p),
        [
            Kind::Going,
            Kind::Chats,
            Kind::InTown,
            Kind::Week,
            Kind::CloseFriends
        ]
    );
    assert_eq!(p.sections[0].when, Some(When::Tonight));
    assert_eq!(p.sections[0].cards[0].people, ["cleo", "sofia"]);
    assert_eq!(ids(&p, Kind::Chats), ["c-jonas", "c-cleo", "c-milo"]);
    assert_eq!(p.sections[2].when, Some(When::Yesterday));
    assert_eq!(ids(&p, Kind::InTown), ["amina", "sofia"]);
    assert_eq!(ids(&p, Kind::Week), ["games", "dinner"]);
    assert_eq!(ids(&p, Kind::CloseFriends), ["lamp"]);
    assert_eq!(p.more.people, ["ravi"]);
}

#[test]
fn afternoon_and_evening_differ_from_the_slot_before() {
    let input = week(at(0, 8, 0));
    let morning = plan(&input);
    let noon = next(&input, &morning, at(0, 13, 0));
    assert_eq!(
        noon.greeting,
        Greeting::PartOfDay {
            weekday: 0,
            slot: Slot::Afternoon
        }
    );
    // An answer owed to Jonas lifts the chats to the third place.
    assert_eq!(
        kinds(&noon),
        [
            Kind::AlsoGoing,
            Kind::CatchUp,
            Kind::Chats,
            Kind::Friends,
            Kind::Week
        ]
    );
    assert_eq!(ids(&noon, Kind::AlsoGoing), ["cleo", "sofia"]);
    assert_eq!(ids(&noon, Kind::CatchUp), ["lena"]);
    assert_eq!(ids(&noon, Kind::Week), ["walk", "potluck"]);
    assert_eq!(ids(&noon, Kind::Friends), ["kickflip"]);

    let evening = next(&input, &noon, at(0, 18, 50));
    assert_eq!(
        kinds(&evening),
        [
            Kind::OnNow,
            Kind::AlsoGoing,
            Kind::Chats,
            Kind::Tomorrow,
            Kind::CloseFriends
        ]
    );
    assert_eq!(ids(&evening, Kind::OnNow), ["crafting"]);
    assert_eq!(ids(&evening, Kind::Tomorrow), ["games", "dinner"]);
}

#[test]
fn picks_stay_within_a_slot_and_real_news_comes_at_once() {
    let input = week(at(0, 9, 0));
    let first = plan(&input);
    assert_eq!(next(&input, &first, at(0, 10, 0)).sections, first.sections);

    let mut news = input.clone();
    news.posts.push(post("new", "jonas", at(0, 9, 2)));
    let after = next(&news, &first, at(0, 9, 5));
    assert_eq!(ids(&after, Kind::CloseFriends), ["new"]);
    // Opening a post from Home does not take it away.
    news.posts.iter_mut().for_each(|p| p.seen = true);
    let seen = next(&news, &after, at(0, 9, 10));
    assert_eq!(ids(&seen, Kind::CloseFriends), ["new"]);
}

#[test]
fn nobody_has_two_cards() {
    let input = week(at(0, 8, 0));
    let mut last = plan(&input);
    for hour in [8, 13, 18, 19, 23, 32, 37, 42, 56, 61, 66] {
        last = next(&input, &last, at(0, hour, 0));
        let mut seen = BTreeSet::new();
        for s in last.sections.iter().filter(|s| s.kind != Kind::Chats) {
            for c in &s.cards {
                assert!(seen.insert(c.key.clone()), "{} at {hour}", c.key);
                if matches!(s.kind, Kind::Friends | Kind::CloseFriends) {
                    let author = format!("person:{}", c.people[0]);
                    assert!(seen.insert(author.clone()), "{author} at {hour}");
                }
            }
        }
    }
}

#[test]
fn checked_in() {
    let mut input = week(at(0, 19, 30));
    input.checkin = Some(Checkin {
        event: "crafting".into(),
        ends_ms: at(0, 22, 0),
        here: vec!["ravi".into(), "sofia".into(), "cleo".into()],
    });
    input
        .events
        .push(event("soup", at(0, 22, 0), 2, &["cleo", "sofia"]));
    let p = plan(&input);
    assert_eq!(
        p.greeting,
        Greeting::AtEvent {
            event: "crafting".into()
        }
    );
    assert_eq!(
        kinds(&p),
        [Kind::HereNow, Kind::MyCode, Kind::AfterThis, Kind::Chats]
    );
    assert_eq!(ids(&p, Kind::HereNow), ["cleo", "sofia", "ravi"]);
    assert_eq!(ids(&p, Kind::AfterThis), ["soup"]);
    // The event is over: no longer "at".
    input.now_ms = at(0, 22, 0);
    assert!(!matches!(plan(&input).greeting, Greeting::AtEvent { .. }));
}

#[test]
fn the_day_after_meeting_people() {
    let mut input = week(at(1, 9, 0));
    for (id, shared) in [("noa", 2), ("ravi2", 1), ("elif", 1), ("kim", 0)] {
        input.people.push(Person {
            met_event: Some("crafting".into()),
            met_ms: Some(at(0, 20, 0)),
            interests: tags(&["crafts", "board_games"][..shared]),
            ..person(id, Relation::Met)
        });
    }
    input.events[5].people.push("noa".into());
    let p = plan(&input);
    assert_eq!(
        p.greeting,
        Greeting::MetYesterday {
            event: "crafting".into(),
            count: 4
        }
    );
    assert_eq!(
        kinds(&p),
        [
            Kind::SayMore,
            Kind::StayInTouch,
            Kind::Chats,
            Kind::SeeAgain,
            Kind::CloseFriends
        ]
    );
    assert_eq!(ids(&p, Kind::SayMore), ["noa"]);
    assert_eq!(ids(&p, Kind::StayInTouch), ["elif", "ravi2"]);
    assert_eq!(ids(&p, Kind::SeeAgain), ["rehearsal"]);
    // The afternoon starts with someone else.
    assert_eq!(ids(&next(&input, &p, at(1, 13, 0)), Kind::SayMore), ["kim"]);
    // Two days later it is an ordinary day again.
    input.now_ms = at(2, 9, 0);
    assert!(!matches!(
        plan(&input).greeting,
        Greeting::MetYesterday { .. }
    ));
}

#[test]
fn a_day_without_plans() {
    let mut input = week(at(-1, 10, 0));
    input.events[0].start_ms = at(2, 11, 0);
    input.events[0].end_ms = at(2, 13, 0);
    input.people[0].last_talk_ms = Some(at(-36, 12, 0));
    let p = plan(&input);
    assert_eq!(p.greeting, Greeting::Day { weekday: 6 });
    assert_eq!(
        kinds(&p)[..5],
        [
            Kind::Going,
            Kind::Chats,
            Kind::InTown,
            Kind::CatchUp,
            Kind::Week
        ]
    );
    assert_eq!(p.sections[0].when, Some(When::Later));
}

#[test]
fn the_first_day() {
    let input = Input {
        people: vec![person("ravi", Relation::Other)],
        events: vec![event("beginners", at(0, 18, 0), 3, &["ravi"])],
        now_ms: at(0, 9, 0),
        utc_offset: BERLIN,
        ..Default::default()
    };
    let p = plan(&input);
    assert_eq!(p.greeting, Greeting::GoodToSeeYou);
    assert_eq!(kinds(&p), [Kind::MyCode, Kind::Week, Kind::BringPeople]);
    // Who goes is named only for people you know.
    assert!(p.sections[1].cards[0].people.is_empty());
    assert_eq!(
        kinds(&plan(&Input::default())),
        [Kind::MyCode, Kind::BringPeople]
    );
}

#[test]
fn excluded_people_events_and_posts_never_show() {
    let mut input = week(at(0, 8, 0));
    for p in &mut input.people {
        p.excluded = ["sofia", "lena", "jonas", "ravi"].contains(&p.id.as_str());
    }
    input.events[1].excluded = true;
    input.booked = vec![Booked {
        person: "lena".into(),
        at_ms: at(0, 18, 30),
    }];
    let mut last = plan(&input);
    for hour in [8, 13, 18, 20] {
        last = next(&input, &last, at(0, hour, 0));
        let text = serde_json::to_string(&(&last.sections, &last.more)).unwrap();
        for gone in [
            "sofia", "lena", "jonas", "ravi", "dinner", "lamp", "playing",
        ] {
            assert!(!text.contains(gone), "{gone} at {hour}: {text}");
        }
    }
}

#[test]
fn only_events_of_the_next_seven_days_within_fifty_kilometres() {
    let mut input = week(at(0, 8, 0));
    input.events = vec![
        event("late", at(7, 8, 1), 1, &["cleo"]),
        event("last", at(7, 8, 0), 1, &[]),
        Event {
            distance_km: Some(50.1),
            ..event("far", at(1, 8, 0), 1, &["cleo"])
        },
        Event {
            distance_km: None,
            ..event("nowhere", at(1, 8, 0), 1, &["cleo"])
        },
        Event {
            interests: tags(&["crafts"]),
            ..event("mine", at(5, 8, 0), 1, &[])
        },
    ];
    assert_eq!(ids(&plan(&input), Kind::Week), ["mine", "last"]);
}

#[test]
fn catch_up_order_and_reminder_agree() {
    let quiet = |id: &str, relation, days: i64| Person {
        last_talk_ms: Some(at(-days, 12, 0)),
        ..person(id, relation)
    };
    let mut input = Input {
        now_ms: at(0, 13, 0),
        utc_offset: BERLIN,
        people: vec![
            quiet("other", Relation::Other, 300),
            quiet("met-long", Relation::Met, 200),
            quiet("met", Relation::Met, 20),
            quiet("close", Relation::Close, 15),
            quiet("recent", Relation::Close, 10),
        ],
        ..Default::default()
    };
    let order = |i: &Input| -> Vec<String> {
        socialhub_home::catch_up::ranked(i)
            .iter()
            .map(|p| p.id.clone())
            .collect()
    };
    assert_eq!(order(&input), ["close", "met-long", "met", "other"]);
    // One person a day; the next day someone else.
    let today = plan(&input);
    assert_eq!(ids(&today, Kind::CatchUp), ["close"]);
    let evening = next(&input, &today, at(0, 20, 0));
    assert_eq!(ids(&evening, Kind::CatchUp), ["close"]);
    let tomorrow = next(&input, &evening, at(1, 13, 0));
    assert_eq!(ids(&tomorrow, Kind::CatchUp), ["met-long"]);
    // A reminder booked for today decides.
    input.booked = vec![Booked {
        person: "met".into(),
        at_ms: at(0, 18, 30),
    }];
    assert_eq!(ids(&plan(&input), Kind::CatchUp), ["met"]);
    input.booked.clear();
    // "Don't suggest", "we're in touch" and the four weeks after a reminder.
    let s = |ms: i64| Some(ms / 1000);
    input.marks = BTreeMap::from([
        (
            "close".into(),
            Mark {
                never: true,
                ..Default::default()
            },
        ),
        (
            "met-long".into(),
            Mark {
                skip_until: s(at(3, 0, 0)),
                ..Default::default()
            },
        ),
        (
            "met".into(),
            Mark {
                nudged_at: s(at(-27, 0, 0)),
                ..Default::default()
            },
        ),
    ]);
    assert_eq!(order(&input), ["other"]);
}

#[test]
fn early_late_or_unknown_there_means_chat_first() {
    let mut input = week(at(0, 13, 0));
    let mut first = |offsets: Vec<i32>, hour, minute| {
        input.people[0].utc_offsets = offsets;
        input.now_ms = at(0, hour, minute);
        input.events[0].start_ms = at(1, 19, 0);
        input.events[0].end_ms = at(1, 22, 0);
        let p = plan(&input);
        let s = p.sections.iter().find(|s| s.kind == Kind::CatchUp).unwrap();
        assert_eq!(s.cards[0].id, "lena");
        assert_eq!(s.cards[0].chat_button, Some(ChatButton::AskFirst));
        s.cards[0].chat_first
    };
    assert!(first(vec![BERLIN], 8, 59));
    assert!(!first(vec![BERLIN], 9, 0));
    assert!(!first(vec![BERLIN], 20, 59));
    assert!(first(vec![BERLIN], 21, 0));
    assert!(first(vec![], 13, 0));
    // New York and Los Angeles at 16:00 in Berlin: 10:00 and 7:00.
    assert!(first(vec![-300, -480], 16, 0));
    assert!(!first(vec![-300, -480], 18, 0));
}

#[test]
fn a_birthday_is_in_the_top_three_all_day() {
    let mut input = week(at(0, 8, 0));
    input.people[3].birthday = Some(Birthday { m: 12, d: 28 });
    let mut last = plan(&input);
    for hour in [8, 13, 18] {
        last = next(&input, &last, at(0, hour, 0));
        let place = last
            .sections
            .iter()
            .position(|s| s.cards.iter().any(|c| c.birthday && c.id == "milo"));
        assert!(place.is_some_and(|i| i < 3), "{place:?} at {hour}");
        let chats = last.sections.iter().position(|s| s.kind == Kind::Chats);
        assert!(chats.is_some_and(|i| i < 3), "{chats:?} at {hour}");
    }
}

#[test]
fn not_now_and_never() {
    let input = week(at(0, 8, 0));
    let mut p = plan(&input);
    hide(&mut p.history, "person:sofia", at(0, 8, 1), BERLIN, false);
    hide(&mut p.history, "event:games", at(0, 8, 1), BERLIN, true);
    let later = next(&input, &p, at(0, 8, 2));
    assert_eq!(ids(&later, Kind::InTown), ["amina"]);
    assert!(!ids(&later, Kind::Week).contains(&"games"));
    let tomorrow = next(&input, &later, at(1, 8, 0));
    assert!(ids(&tomorrow, Kind::InTown).contains(&"sofia"));
    assert!(!tomorrow.history.hidden.contains_key("person:sofia"));
    assert!(tomorrow.history.hidden.contains_key("event:games"));
}

#[test]
fn a_visitors_picks_are_the_interest_filter() {
    let tagged = |id: &str, start, list: &[&str]| Event {
        interests: tags(list),
        ..event(id, start, 2, &[])
    };
    let space = |id: &str, open_now, list: &[&str]| Space {
        id: id.into(),
        interests: tags(list),
        open_now,
        distance_km: Some(1.0),
        excluded: false,
    };
    let who = |id: &str, list: &[&str]| Person {
        interests: tags(list),
        ..person(id, Relation::Other)
    };
    let mut input = VisitorInput {
        now_ms: at(0, 9, 0),
        events: vec![
            tagged("walk", at(2, 11, 0), &["hiking"]),
            tagged("chess", at(2, 15, 0), &["chess"]),
            tagged("sewing", at(1, 19, 0), &["sewing"]),
            tagged("mending", at(9, 16, 0), &["visible_mending"]),
        ],
        people: vec![who("anton", &["hiking"]), who("elif", &["chess", "sewing"])],
        spaces: vec![
            space("park", false, &["hiking"]),
            space("workshop", true, &["sewing"]),
        ],
        ..Default::default()
    };
    let all = visitor(&input);
    assert!(all.interests.is_empty());
    assert_eq!(all.week, ["sewing", "walk", "chess"]);
    assert_eq!(all.people.len(), 2);
    input.picks = vec![
        Pick {
            category: "games".into(),
            interests: tags(&["chess", "board_games"]),
        },
        Pick {
            category: "crafts".into(),
            interests: tags(&["sewing", "visible_mending"]),
        },
    ];
    let p = visitor(&input);
    assert_eq!(
        p.interests,
        ["board_games", "chess", "sewing", "visible_mending"]
    );
    assert_eq!(p.week, ["sewing", "chess"]);
    assert_eq!(p.next_week, ["mending"]);
    assert_eq!(p.people, ["elif"]);
    assert_eq!(p.spaces, ["workshop"]);
}

#[test]
fn json_in_and_out() {
    let out = socialhub_home::call(
        "plan",
        r#"{"now_ms":0,"people":[{"id":"a","relation":"met"}]}"#,
    );
    let value: serde_json::Value = serde_json::from_str(&out.unwrap()).unwrap();
    assert_eq!(value["greeting"]["kind"], "day");
    // The history survives the round trip, "for good" included.
    let mut h = History::default();
    hide(&mut h, "post:x", 0, 0, true);
    let text = serde_json::to_string(&h).unwrap();
    assert_eq!(serde_json::from_str::<History>(&text).unwrap(), h);
    assert!(socialhub_home::call("plan", "[").is_err());
    assert!(socialhub_home::call("other", "{}").is_err());
}

#[test]
fn hiding_through_the_binding_survives_javascript_numbers() {
    let answer = socialhub_home::call(
        "hide",
        r#"{"history":{},"key":"person:a","now_ms":1,"utc_offset":0,"for_good":true}"#,
    )
    .unwrap();
    assert!(answer.contains("\"person:a\":9007199254740991"), "{answer}");
}

#[test]
fn finer_topics_are_those_near_here_most_first() {
    let tags = |ids: &[&str]| {
        ids.iter()
            .map(|s| s.to_string())
            .collect::<std::collections::BTreeSet<_>>()
    };
    let event = |id: &str, km: f64, ids: &[&str]| Event {
        id: id.into(),
        start_ms: 2_000,
        end_ms: 3_000,
        distance_km: Some(km),
        interests: tags(ids),
        ..Default::default()
    };
    let input = VisitorInput {
        now_ms: 1_000,
        picks: vec![Pick {
            category: "crafts".into(),
            interests: tags(&["sewing"]),
        }],
        topics: vec![
            Pick {
                category: "crafts".into(),
                interests: tags(&["knitting", "sewing", "ceramics"]),
            },
            Pick {
                category: "games".into(),
                interests: tags(&["chess", "darts"]),
            },
        ],
        people: vec![Person {
            id: "p".into(),
            interests: tags(&["sewing"]),
            ..Default::default()
        }],
        events: vec![
            event("a", 3.0, &["knitting", "chess"]),
            event("b", 3.0, &["sewing"]),
            event("far", 400.0, &["ceramics", "darts"]),
        ],
        ..Default::default()
    };
    let topics = visitor(&input).topics;
    assert_eq!(topics["crafts"], ["sewing", "knitting"]);
    // Only chess is near: one topic is no choice.
    assert!(!topics.contains_key("games"));
}
