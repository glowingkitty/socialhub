import { expect, test } from "@playwright/test";
import { HISTORY_LIMIT, isOver, joinedFirst, keepHistory, pastJoined, planReminders, savedFirst, splitByTime, upcomingJoined } from "../../src/lib/joined";
import { distanceKm } from "../../src/lib/list-groups";
import type { EventItem, SpaceItem } from "../../src/lib/types";

const now = new Date("2026-12-16T07:00:00").getTime();
const event = (id: string, startsAt: string, going = true, extra: Partial<EventItem> = {}) =>
  ({ id, title: id, venue: "Hall", startsAt, going, ...extra }) as EventItem;

test("upcoming keeps joined future events, soonest first; nearby pins joined ones", () => {
  const events = [event("later", "2026-12-20T18:00:00"), event("over", "2026-12-10T18:00:00"),
    event("not", "2026-12-17T18:00:00", false), event("soon", "2026-12-17T18:00:00")];
  expect(upcomingJoined(events, now).map((e) => e.id)).toEqual(["soon", "later"]);
  expect(joinedFirst(events).map((e) => e.id)).toEqual(["over", "soon", "later", "not"]);
});

test("saved spaces come first, then the nearest", () => {
  const space = (id: string, saved: boolean, latitude: number) => ({ id, saved, latitude, longitude: 13.4 }) as SpaceItem;
  const spaces = [space("far", false, 52.6), space("near", false, 52.51), space("saved-far", true, 52.7)];
  const sorted = savedFirst(spaces, { latitude: 52.5, longitude: 13.4 },
    (s) => ({ latitude: s.latitude!, longitude: s.longitude! }), distanceKm);
  expect(sorted.map((s) => s.id)).toEqual(["saved-far", "near", "far"]);
});

test("reminders: the morning and an hour before, moved by a change and gone after leaving", () => {
  const time = (at: number) => new Date(at).toTimeString().slice(0, 5);
  const joined = event("a", "2026-12-16T18:00:00");
  expect(planReminders([joined], now, time).map((r) => [r.kind, time(r.at), r.place])).toEqual([["morning", "08:00", "Hall"], ["soon", "17:00", "Hall"]]);
  expect(planReminders([{ ...joined, startsAt: "2026-12-16T20:00:00" }], now, time).map((r) => time(r.at))).toEqual(["08:00", "19:00"]);
  expect(planReminders([{ ...joined, going: false }], now, time)).toEqual([]);
  expect(planReminders([event("early", "2026-12-17T09:00:00")], now, time).map((r) => r.kind)).toEqual(["soon"]);
  expect(planReminders([{ ...joined, audience: "met" }], now, time)[0].place).toBe("");
  expect(planReminders([{ ...joined, endsAt: "2026-12-16T22:00:00" }], now, time).map((r) => [r.time, r.endTime])[0]).toEqual(["18:00", "22:00"]);
  expect(planReminders([joined], now, time)[0].endTime).toBe("21:00");
});

test("interested events follow the going ones and get one softer reminder", () => {
  const time = (at: number) => new Date(at).toTimeString().slice(0, 5);
  const events = [event("maybe", "2026-12-16T18:00:00", false, { interested: true }), event("later", "2026-12-20T18:00:00"),
    event("neither", "2026-12-17T18:00:00", false)];
  expect(upcomingJoined(events, now).map((e) => e.id)).toEqual(["later", "maybe"]);
  expect(joinedFirst(events).map((e) => e.id)).toEqual(["later", "maybe", "neither"]);
  const reminders = planReminders([events[0]], now, time);
  expect(reminders.map((r) => [r.kind, time(r.at), r.interested])).toEqual([["morning", "08:00", true]]);
});

test("the calendar file is tentative and free for interested, busy for going, and updates one entry", async () => {
  const { withAvailability } = await import("../../src/lib/gatherings");
  const base = "BEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\nUID:x@socialhub.events\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n";
  const maybe = withAvailability(base, "interested", 60_000);
  expect(maybe).toContain("STATUS:TENTATIVE");
  expect(maybe).toContain("TRANSP:TRANSPARENT");
  const going = withAvailability(maybe, "going", 120_000);
  expect(going).toContain("STATUS:CONFIRMED");
  expect(going).toContain("TRANSP:OPAQUE");
  expect(going).not.toContain("TENTATIVE");
  expect(going.match(/UID:/g)).toHaveLength(1);
  expect(going).toContain("SEQUENCE:2");
});

test("past: events you went to, were interested in or host, newest first, once each", () => {
  const events = [event("older", "2026-12-01T18:00:00"), event("newer", "2026-12-12T18:00:00"),
    event("future", "2026-12-20T18:00:00"), event("not-mine", "2026-12-11T18:00:00", false),
    event("interested", "2026-12-05T18:00:00", false, { interested: true }), event("hosted", "2026-12-08T18:00:00", false, { own: true }),
    event("filler", "2026-12-09T18:00:00", true, { dummy: true }), event("newer", "2026-12-12T18:00:00")];
  expect(pastJoined(events, now).map((e) => e.id)).toEqual(["newer", "hosted", "interested", "older"]);
  // Still on: it ends later today.
  expect(isOver(event("on", "2026-12-16T05:00:00", true, { endsAt: "2026-12-16T09:00:00" }), now)).toBe(false);
  expect(isOver(event("done", "2026-12-16T02:00:00"), now)).toBe(true);
});

test("a profile's events split at now: upcoming as given, past newest first", () => {
  const { upcoming, past } = splitByTime([event("b", "2026-12-20T18:00:00"), event("old", "2026-11-01T18:00:00"),
    event("a", "2026-12-18T18:00:00"), event("recent", "2026-12-14T18:00:00")], now);
  expect(upcoming.map((e) => e.id)).toEqual(["b", "a"]);
  expect(past.map((e) => e.id)).toEqual(["recent", "old"]);
});

test("the history keeps answered events after they end, drops left ones and stays bounded", () => {
  const start = (e: EventItem) => new Date(e.startsAt!).getTime();
  const keep = (e: EventItem) => e.going || !!e.interested;
  const kept = keepHistory([], [event("went", "2026-12-01T18:00:00"), event("left", "2026-12-02T18:00:00"),
    event("skip", "2026-12-03T18:00:00", false)], keep, start);
  expect(kept.map((e) => e.id)).toEqual(["left", "went"]);
  // The server no longer lists "went" (it ended); "left" comes back without an answer.
  const next = keepHistory(kept, [event("left", "2026-12-02T18:00:00", false), event("new", "2026-12-20T18:00:00")], keep, start);
  expect(next.map((e) => e.id)).toEqual(["new", "went"]);
  const many = Array.from({ length: HISTORY_LIMIT + 5 }, (_, i) => event(`e${i}`, new Date(now - i * 3600_000).toISOString()));
  const bounded = keepHistory([], many, keep, start);
  expect(bounded).toHaveLength(HISTORY_LIMIT);
  expect(bounded[0].id).toBe("e0");
});
