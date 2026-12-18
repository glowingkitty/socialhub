/**
 * Birthdays (docs/specs/birthdays.md). Pure rules shared with the Apple app (`Birthdays.swift`):
 * validation, the 29 Feb rule, who has a birthday today, and the reminder plan.
 *
 * The day is `{m, d, y?}`. Sharing is decided by the core (`crates/socialhub-client-core/src/
 * birthday.rs`): the own birthday travels only inside the encrypted peer card to the chosen
 * audience; a birthday for an imported contact is a private contact field.
 */
export interface BirthdayDay { m: number; d: number; y?: number }
export type BirthdayAudience = "nobody" | "close" | "met";
export interface OwnBirthday {
  day: BirthdayDay | null;
  /** The year is shared only when this is on ("Show my age / year"). */
  show_year: boolean;
  audience: BirthdayAudience;
  /** The "Birthday reminders" switch (on by default). */
  reminders: boolean;
}
export const DEFAULT_OWN_BIRTHDAY: OwnBirthday = { day: null, show_year: false, audience: "close", reminders: true };
/** Translation keys of the visibility choices (`profile` namespace). */
export const AUDIENCE_KEYS = { nobody: "profile.birthdayAudienceNobody", close: "profile.birthdayAudienceClose", met: "profile.birthdayAudienceMet" } as const;

const DAYS = [31, 29, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];
export const isLeap = (y: number) => (y % 4 === 0 && y % 100 !== 0) || y % 400 === 0;

/** The same rule as the core: month, day, an optional year, 29 Feb only in a leap year. */
export function validDay(day: unknown): day is BirthdayDay {
  if (!day || typeof day !== "object") return false;
  const { m, d, y, ...rest } = day as Record<string, unknown>;
  if (Object.keys(rest).length) return false;
  if (!Number.isInteger(m) || !Number.isInteger(d)) return false;
  const [mm, dd] = [m as number, d as number];
  if (mm < 1 || mm > 12 || dd < 1 || dd > DAYS[mm - 1]) return false;
  if (y === undefined) return true;
  if (!Number.isInteger(y) || (y as number) < 1900 || (y as number) > 2200) return false;
  return !(mm === 2 && dd === 29) || isLeap(y as number);
}

/** A person's day in `year`: 29 Feb is celebrated on 28 Feb in a year that has no 29 Feb. */
export function dayIn(day: BirthdayDay, year: number): { m: number; d: number } {
  return day.m === 2 && day.d === 29 && !isLeap(year) ? { m: 2, d: 28 } : { m: day.m, d: day.d };
}

export interface CalendarDay { y: number; m: number; d: number }
export const calendarDay = (date: Date): CalendarDay => ({ y: date.getFullYear(), m: date.getMonth() + 1, d: date.getDate() });

export function isBirthday(day: BirthdayDay, today: CalendarDay): boolean {
  const on = dayIn(day, today.y);
  return on.m === today.m && on.d === today.d;
}

/** The age they turn, when the year is known. */
export function turning(day: BirthdayDay, today: CalendarDay): number | null {
  return day.y === undefined ? null : today.y - day.y;
}

export interface BirthdayPerson {
  /** A person id, or `contact:<id>` for an imported contact (the catch-up key). */
  key: string;
  name: string;
  day: BirthdayDay;
}
export interface BirthdayReminder {
  /** One per person and year; the same on every device, so a booked reminder is replaced, not doubled. */
  id: string;
  key: string;
  name: string;
  at: Date;
}
/** Local morning time of the reminder. */
export const REMINDER_HOUR = 9;

/** Today's birthdays as reminders at 09:00 local; none when the switch is off. Each person once. */
export function reminders(people: BirthdayPerson[], now: Date, on: boolean): BirthdayReminder[] {
  if (!on) return [];
  const today = calendarDay(now);
  const seen = new Set<string>();
  const out: BirthdayReminder[] = [];
  for (const p of people) {
    if (seen.has(p.key) || !validDay(p.day) || !isBirthday(p.day, today)) continue;
    seen.add(p.key);
    out.push({
      id: `birthday.${p.key}.${today.y}`, key: p.key, name: p.name,
      at: new Date(today.y, today.m - 1, today.d, REMINDER_HOUR, 0, 0, 0),
    });
  }
  return out.sort((a, b) => a.key.localeCompare(b.key));
}

/**
 * A birthday reminder replaces that day's catch-up nudge for the same person: the days (as
 * `YYYY-MM-DD`) per person key on which a nudge must be dropped (`CatchUp.Input.occasions`).
 */
export function occasions(people: BirthdayPerson[], now: Date, on: boolean): { key: string; day: string }[] {
  return reminders(people, now, on).map((r) => ({ key: r.key, day: dayString(r.at) }));
}
export const dayString = (d: Date) => `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;

/** One device books: the reminder goes out only on the device that holds the lease. */
export const shouldBook = (isBooker: boolean, on: boolean) => isBooker && on;
