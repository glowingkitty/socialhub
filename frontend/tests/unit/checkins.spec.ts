import { expect, test } from "@playwright/test";
import {
  bannerFor, checkinTarget, DEFAULT_SETTINGS, nearSavedSpace, offeredEvents, orderHere, visibleSpaceCheckins, windowOf, windowOpen,
} from "../../src/lib/checkins";
import type { EventItem, SpaceItem } from "../../src/lib/types";

const at = (iso: string) => new Date(iso).getTime();
const event = (id: string, startsAt: string, endsAt: string, extra: Partial<EventItem> = {}) =>
  ({ id, title: id, startsAt, endsAt, going: false, interested: false, attendees: [], x: 0, y: 0, ...extra }) as EventItem;
const space = (id: string, saved: boolean, latitude?: number, longitude?: number) =>
  ({ id, title: id, saved, latitude, longitude, x: 0, y: 0 }) as SpaceItem;

const congress = event("40c3", "2026-12-27T00:00:00+01:00", "2026-12-31T00:00:00+01:00");
// Marking a talk counts for the conference.
const talk = event("40c3-talk", "2026-12-28T10:00:00Z", "2026-12-28T11:00:00Z", { parentEventId: "40c3", interested: true });
const none = { event: null, space: null };

test("the window opens 15 minutes before the start and closes at the end", () => {
  const e = event("e", "2026-12-28T10:00:00Z", "2026-12-28T12:00:00Z");
  expect(windowOpen(e, at("2026-12-28T09:44:00Z"))).toBe(false);
  expect(windowOpen(e, at("2026-12-28T09:45:00Z"))).toBe(true);
  expect(windowOpen(e, at("2026-12-28T11:59:00Z"))).toBe(true);
  expect(windowOpen(e, at("2026-12-28T12:00:00Z"))).toBe(false);
  expect(windowOf(e)).toEqual({ starts_at: "2026-12-28T10:00:00.000Z", ends_at: "2026-12-28T12:00:00.000Z" });
});

test("only joined or interested events, a talk counts for its conference, once", () => {
  const events = [congress, talk, event("other", "2026-12-28T09:00:00Z", "2026-12-28T20:00:00Z")];
  expect(checkinTarget(talk, events).id).toBe("40c3");
  const offered = offeredEvents(events, at("2026-12-28T15:00:00Z"));
  expect(offered.map((e) => e.id)).toEqual(["40c3"]);
  // After the conference: nothing.
  expect(offeredEvents(events, at("2026-12-31T01:00:00Z"))).toEqual([]);
});

test("the banner: an event on now, not while checked in, not after Not now, not with check-ins off", () => {
  const events = [congress, talk];
  const now = at("2026-12-28T15:00:00Z");
  const base = { settings: DEFAULT_SETTINGS, events, spaces: [], own: none, dismissed: [], now };
  expect(bannerFor(base)).toMatchObject({ kind: "event", event: { id: "40c3" } });
  expect(bannerFor({ ...base, own: { event: { eventId: "40c3", endsAt: "2026-12-30T23:00:00Z" }, space: null } })).toBeNull();
  expect(bannerFor({ ...base, dismissed: ["40c3"] })).toBeNull();
  expect(bannerFor({ ...base, settings: { ...DEFAULT_SETTINGS, enabled: false } })).toBeNull();
  // An ended check-in offers it again.
  expect(bannerFor({ ...base, own: { event: { eventId: "40c3", endsAt: "2026-12-28T14:00:00Z" }, space: null } })).not.toBeNull();
});

test("near a saved space: only saved, not muted, within 150 m, only with suggestions on", () => {
  const spaces = [space("xhain", true, 52.5132, 13.4537), space("cafe", false, 52.5132, 13.4537), space("far", true, 52.6, 13.5)];
  const here = { latitude: 52.5135, longitude: 13.4539 };
  expect(nearSavedSpace(spaces, here, [])?.id).toBe("xhain");
  expect(nearSavedSpace(spaces, here, ["xhain"])).toBeNull();
  expect(nearSavedSpace(spaces, null, [])).toBeNull();
  const base = { settings: DEFAULT_SETTINGS, events: [], spaces, own: none, near: here, dismissed: [], now: 0 };
  expect(bannerFor(base)).toBeNull();
  expect(bannerFor({ ...base, settings: { ...DEFAULT_SETTINGS, nearby: true } })).toMatchObject({ kind: "space", space: { id: "xhain" } });
  expect(bannerFor({ ...base, settings: { ...DEFAULT_SETTINGS, nearby: true },
    own: { event: null, space: { spaceId: "xhain", until: 10, audience: "met", notify: false } } })).toBeNull();
});

test("At 40C3 now: met first, then shared interests, then check-in order", () => {
  const people = [
    { id: "a", met: false, shared: 0 }, { id: "b", met: false, shared: 3 }, { id: "c", met: true, shared: 0 },
    { id: "d", met: false, shared: 3 }, { id: "e", met: true, shared: 1 },
  ];
  expect(orderHere(people, (p) => p.shared).map((p) => p.id)).toEqual(["e", "c", "b", "d", "a"]);
});

test("received space check-ins show only at spaces saved here, running and not muted", () => {
  const received = {
    anna: { s: "xhain", u: 100 }, bo: { s: "garden", u: 100 }, cy: { s: "xhain", u: 10 }, di: { s: "muted", u: 100 },
  };
  expect(visibleSpaceCheckins(received, new Set(["xhain", "muted"]), ["muted"], 50)).toEqual({ anna: { s: "xhain", u: 100 } });
});
