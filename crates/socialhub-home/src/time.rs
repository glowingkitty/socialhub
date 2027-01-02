//! Calendar arithmetic on the clock the client passes in.
use crate::model::{Birthday, Slot};

pub const MINUTE_MS: i64 = 60_000;
pub const DAY_MS: i64 = 86_400_000;
/// The night belongs to the evening before: Home's day turns at 6:00.
const DAY_START_MIN: i64 = 6 * 60;

fn local(ms: i64, offset: i32) -> i64 {
    ms + i64::from(offset) * MINUTE_MS
}
/// Days since 1970 on the local calendar.
pub fn day(ms: i64, offset: i32) -> i64 {
    local(ms, offset).div_euclid(DAY_MS)
}
pub fn minute(ms: i64, offset: i32) -> i64 {
    local(ms, offset).rem_euclid(DAY_MS) / MINUTE_MS
}
pub fn home_day(ms: i64, offset: i32) -> i64 {
    day(ms - DAY_START_MIN * MINUTE_MS, offset)
}
pub fn slot(ms: i64, offset: i32) -> Slot {
    match minute(ms, offset) / 60 {
        6..=11 => Slot::Morning,
        12..=17 => Slot::Afternoon,
        _ => Slot::Evening,
    }
}
/// 0 is Monday (1 January 1970 was a Thursday).
pub fn weekday(day: i64) -> i64 {
    (day + 3).rem_euclid(7)
}
/// Year, month and day of a day number (proleptic Gregorian).
pub fn date(day: i64) -> (i64, u32, u32) {
    let z = day + 719_468;
    let era = z.div_euclid(146_097);
    let doe = z.rem_euclid(146_097);
    let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let d = (doy - (153 * mp + 2) / 5 + 1) as u32;
    let m = if mp < 10 { mp + 3 } else { mp - 9 } as u32;
    (yoe + era * 400 + i64::from(m <= 2), m, d)
}
/// 29 February is celebrated on the 28th in a year without one (docs/specs/birthdays.md).
pub fn is_birthday(b: Birthday, day: i64) -> bool {
    let (y, m, d) = date(day);
    let leap = (y % 4 == 0 && y % 100 != 0) || y % 400 == 0;
    let on = if (b.m, b.d) == (2, 29) && !leap {
        28
    } else {
        b.d
    };
    (b.m, on) == (m, d)
}
/// Between 9:00 and 21:00 at every offset they may be in. Unknown counts as no.
pub fn good_to_call(now_ms: i64, offsets: &[i32]) -> bool {
    !offsets.is_empty()
        && offsets
            .iter()
            .all(|o| (9 * 60..21 * 60).contains(&minute(now_ms, *o)))
}
