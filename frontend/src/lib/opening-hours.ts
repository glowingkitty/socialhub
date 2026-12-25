/**
 * A space's opening hours as days, read on this device from the one public text a space has today
 * (`SpaceItem.hours`). Nothing new is stored. Understood: OpenStreetMap's notation for simple weeks
 * ("Mo-Fr 10:00-18:00; Sa 12:00-16:00") and plain entries ("Mon, 19:00–22:00", "Open Saturday ·
 * 14:00–18:00"). Anything else gives `null` and the text is shown as it is: never a guessed week.
 */
/** Minutes since midnight; `end` can pass 24:00. */
export interface Hours { start: number; end: number }
/** Monday to Sunday; `null` is closed. */
export type OpeningWeek = (Hours | null)[];

const DAYS = ["mo", "tu", "we", "th", "fr", "sa", "su"];
const DAY = "(?:mo(?:n(?:day)?)?|tu(?:e(?:s(?:day)?)?)?|we(?:d(?:nesday)?)?|th(?:u(?:r(?:s(?:day)?)?)?)?|fr(?:i(?:day)?)?|sa(?:t(?:urday)?)?|su(?:n(?:day)?)?)";
const TIME = "(\\d{1,2}):(\\d{2})\\s*[-–]\\s*(\\d{1,2}):(\\d{2})";
const RULE = new RegExp(`^(?:open\\s+)?(${DAY}(?:\\s*[-–,]\\s*${DAY})*)(?:\\s*[·,:]\\s*|\\s+)${TIME}$`, "i");
const CLOSED = new RegExp(`^(${DAY}(?:\\s*[-–,]\\s*${DAY})*)\\s+(?:off|closed)$`, "i");

const dayIndex = (name: string) => DAYS.indexOf(name.trim().slice(0, 2).toLowerCase());
function days(text: string): number[] {
  return text.split(",").flatMap((part) => {
    const [from, to] = part.split(/[-–]/).map(dayIndex);
    if (to === undefined) return [from];
    return Array.from({ length: (to - from + 7) % 7 + 1 }, (_, index) => (from + index) % 7);
  });
}

export function parseOpeningHours(text: string | undefined): OpeningWeek | null {
  const source = text?.trim();
  if (!source) return null;
  const week: OpeningWeek = Array(7).fill(null);
  if (source === "24/7") return week.map(() => ({ start: 0, end: 1440 }));
  let open = false;
  const rules = source.split(";").map((rule) => rule.trim()).filter(Boolean);
  for (const rule of rules) {
    // A leading name for the opening ("Open community evening · Mon, 19:00–22:00") says nothing about when.
    const closed = CLOSED.exec(rule);
    const match = closed ?? RULE.exec(rule) ?? (rules.length === 1 && rule.includes("·") ? RULE.exec(rule.slice(rule.indexOf("·") + 1).trim()) : null);
    if (!match) return null;
    if (closed) { for (const day of days(match[1])) week[day] = null; continue; }
    const [fromHour, fromMinute, toHour, toMinute] = match.slice(2, 6).map(Number);
    if (fromHour > 23 || toHour > 24 || fromMinute > 59 || toMinute > 59 || toHour === 24 && toMinute) return null;
    const start = fromHour * 60 + fromMinute;
    const end = toHour * 60 + toMinute;
    for (const day of days(match[1])) {
      // Two spans on one day don't fit one bar.
      if (week[day]) return null;
      week[day] = { start, end: end > start ? end : end + 1440 };
    }
    open = true;
  }
  return open ? week : null;
}

/** Whether it is open at `now` (device time), else the next opening: `in` days from today. */
export function nextOpening(week: OpeningWeek, now: Date): { open: boolean; day: number; in: number; hours: Hours } | null {
  const today = (now.getDay() + 6) % 7;
  const minute = now.getHours() * 60 + now.getMinutes();
  const yesterday = week[(today + 6) % 7];
  if (yesterday && yesterday.end - 1440 > minute) return { open: true, day: (today + 6) % 7, in: 0, hours: yesterday };
  for (let ahead = 0; ahead <= 7; ahead++) {
    const day = (today + ahead) % 7;
    const hours = week[day];
    if (!hours || ahead === 0 && minute >= hours.end) continue;
    return { open: ahead === 0 && minute >= hours.start, day, in: ahead, hours };
  }
  return null;
}

/** A day's bar on the boards: 9 px closed, 18 to 28 px by how long it is open. */
export const barHeight = (hours: Hours | null) => hours ? Math.round(Math.max(18, Math.min(28, 9 + (hours.end - hours.start) / 20))) : 9;
