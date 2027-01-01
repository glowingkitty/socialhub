import { expect, test } from "@playwright/test";
import {
  activePick, checkinKey, defaultMetPlace, endOfEvening, pickedFor, publicHint, dropMapDuplicates, encodeMetHint, hintForOwnCode, linkMeetingPlace, metTarget, parseMetHint, rankMetEntries,
} from "../../src/lib/met-default";
import type { EventItem, MeetingPlace, SpaceItem } from "../../src/lib/types";

const at = (iso: string) => new Date(iso).getTime();
const NOW = at("2026-12-28T15:00:00Z");
const xhain = { id: "xhain", title: "xHain hack+makespace", category: "Hackerspace", address: "Grünberger Straße 16", city: "Berlin", saved: true, latitude: 52.5132, longitude: 13.4537, x: 0, y: 0 } as SpaceItem;
const ccl = { id: "ccl", title: "CCL Leipzig", category: "Venue", saved: false, latitude: 51.3961, longitude: 12.3986, x: 0, y: 0, kind: "venue" } as SpaceItem;
const event = (id: string, title: string, startsAt: string, endsAt: string, extra: Partial<EventItem> = {}) =>
  ({ id, title, startsAt, endsAt, spaceId: "ccl", venue: "CCL", going: false, interested: false, attendees: [], x: 0, y: 0, latitude: 51.3961, longitude: 12.3986, address: "Sachsen-Platz 1", ...extra }) as EventItem;
const congress = event("40c3", "40C3", "2026-12-27T00:00:00Z", "2026-12-31T00:00:00Z");
const none = { event: null, space: null };
const spaces = [xhain, ccl];

test("1: checked in at an event beats everything else", () => {
  const joinedOther = event("meetup", "Meetup", "2026-12-28T14:00:00Z", "2026-12-28T17:00:00Z", { going: true, spaceId: "xhain" });
  const found = defaultMetPlace({
    now: NOW, events: [congress, joinedOther], spaces, position: { latitude: 52.5132, longitude: 13.4537 },
    own: { event: { eventId: "40c3", endsAt: "2026-12-31T00:00:00Z" }, space: null },
    hint: { kind: "space", id: "xhain" },
  });
  expect(found?.reason).toBe("checkin");
  expect(found?.place).toMatchObject({ name: "40C3", eventId: "40c3", spaceId: "ccl" });
});

test("1: checked in at a space; an ended check-in does not count", () => {
  const own = { event: null, space: { spaceId: "xhain", until: NOW + 60_000, audience: "met" as const, notify: false } };
  expect(defaultMetPlace({ now: NOW, events: [], spaces, own })?.place).toMatchObject({ name: "xHain hack+makespace", spaceId: "xhain" });
  const ended = { event: null, space: { ...own.space, until: NOW - 1 } };
  expect(defaultMetPlace({ now: NOW, events: [], spaces, own: ended })).toBeNull();
  const endedEvent = { event: { eventId: "40c3", endsAt: "2026-12-28T14:00:00Z" }, space: null };
  expect(defaultMetPlace({ now: NOW, events: [congress], spaces, own: endedEvent })).toBeNull();
});

test("2: a joined or Interested event that is on now, a talk counts for its conference", () => {
  const joined = { ...congress, going: true };
  expect(defaultMetPlace({ now: NOW, events: [joined], spaces, own: none })).toMatchObject({ reason: "joined", place: { eventId: "40c3", spaceId: "ccl" } });
  const talk = event("talk", "Talk", "2026-12-28T10:00:00Z", "2026-12-28T11:00:00Z", { parentEventId: "40c3", interested: true });
  expect(defaultMetPlace({ now: at("2026-12-28T10:30:00Z"), events: [congress, talk], spaces, own: none })?.place.eventId).toBe("40c3");
  // Not joined, not on, or over: nothing.
  expect(defaultMetPlace({ now: NOW, events: [congress], spaces, own: none })).toBeNull();
  expect(defaultMetPlace({ now: at("2027-01-02T00:00:00Z"), events: [joined], spaces, own: none })).toBeNull();
});

test("2 beats 3 and 4: a joined event beats a code and a saved space nearby", () => {
  const joined = event("meetup", "Meetup", "2026-12-28T14:00:00Z", "2026-12-28T17:00:00Z", { going: true, spaceId: "ccl" });
  const found = defaultMetPlace({ now: NOW, events: [joined], spaces, own: none, position: { latitude: 52.5132, longitude: 13.4537 }, hint: { kind: "space", id: "xhain" } });
  expect(found?.place.eventId).toBe("meetup");
});

test("3: the code's event or space when nothing of your own applies", () => {
  expect(defaultMetPlace({ now: NOW, events: [congress], spaces, own: none, hint: { kind: "event", id: "40c3" } })).toMatchObject({ reason: "code", place: { eventId: "40c3" } });
  expect(defaultMetPlace({ now: NOW, events: [], spaces, own: none, hint: { kind: "space", id: "xhain" } })).toMatchObject({ reason: "code", place: { spaceId: "xhain" } });
  // An id this device doesn't list gives nothing.
  expect(defaultMetPlace({ now: NOW, events: [], spaces, own: none, hint: { kind: "event", id: "unknown" } })).toBeNull();
});

test("4: a saved space the device is near, never an unsaved one or one far away", () => {
  const near = { latitude: 52.51325, longitude: 13.4538 };
  expect(defaultMetPlace({ now: NOW, events: [], spaces, own: none, position: near })).toMatchObject({ reason: "near", place: { spaceId: "xhain" } });
  expect(defaultMetPlace({ now: NOW, events: [], spaces, own: none, position: { latitude: 51.3961, longitude: 12.3986 } })).toBeNull();
  expect(defaultMetPlace({ now: NOW, events: [], spaces, own: none, position: { latitude: 52.53, longitude: 13.4 } })).toBeNull();
  expect(defaultMetPlace({ now: NOW, events: [], spaces, own: none, position: null })).toBeNull();
});

test("the code names only a public event or space", () => {
  const joined = { ...congress, going: true };
  expect(hintForOwnCode({ now: NOW, events: [joined], spaces, own: none })).toEqual({ kind: "event", id: "40c3" });
  expect(hintForOwnCode({ now: NOW, events: [{ ...joined, audience: "invited" }], spaces, own: none })).toBeNull();
  expect(hintForOwnCode({ now: NOW, events: [], spaces, own: none })).toBeNull();
  const checkedIn = { event: null, space: { spaceId: "xhain", until: NOW + 1, audience: "nobody" as const, notify: false } };
  expect(hintForOwnCode({ now: NOW, events: [], spaces, own: checkedIn })).toEqual({ kind: "space", id: "xhain" });
  expect(parseMetHint(encodeMetHint({ kind: "event", id: "40c3" }))).toEqual({ kind: "event", id: "40c3" });
  expect(parseMetHint("x.1")).toBeNull();
  expect(parseMetHint("e.<script>")).toBeNull();
});

test("your own choice on the code screen: for the evening, until the check-in changes; only public places go into the code", () => {
  const cafe: MeetingPlace = { name: "Café Kreuzberg", source: "search", latitude: 52.5, longitude: 13.4 };
  const pick = { place: cafe, since: NOW, until: endOfEvening(NOW), checkin: "" };
  expect(pick.until - NOW).toBeGreaterThan(0);
  expect(pick.until - NOW).toBeLessThanOrEqual(24 * 3_600_000);
  expect(activePick(pick, NOW + 1, "")).toBe(pick);
  expect(activePick(pick, pick.until, "")).toBeNull();
  const checkedIn = { event: null, space: { spaceId: "xhain", until: NOW + 60_000, audience: "met" as const, notify: false } };
  expect(activePick(pick, NOW + 1, checkinKey(checkedIn, NOW))).toBeNull();
  // Not known yet (guests, offline): the choice counts.
  expect(activePick(pick, NOW + 1, null)).toBe(pick);
  // Someone who scanned in that time gets it, also when this device hears of it the next day.
  expect(pickedFor(pick, NOW + 5_000)).toBe(cafe);
  expect(pickedFor(pick, NOW - 3_600_000)).toBeNull();
  expect(pickedFor({ ...pick, place: null }, NOW + 5_000)).toBeNull();
  expect(publicHint(cafe, [congress], spaces)).toBeNull();
  expect(publicHint({ name: "40C3", eventId: "40c3", source: "nearby" }, [{ ...congress, audience: "invited" }], spaces)).toBeNull();
  expect(publicHint({ name: "xHain", spaceId: "xhain", source: "nearby" }, [], spaces)).toEqual({ kind: "space", id: "xhain" });
});

test("linking: an OSM place that is a space by name and spot gets its link, others stay", () => {
  const osm: MeetingPlace = { name: "xHain Hack+Makespace", latitude: 52.51321, longitude: 13.45371, source: "nearby", osmId: "node/1" };
  expect(linkMeetingPlace(osm, spaces)).toEqual({ ...osm, spaceId: "xhain" });
  const farAway = { ...osm, latitude: 52.52, longitude: 13.4 };
  expect(linkMeetingPlace(farAway, spaces)).toEqual(farAway);
  const otherName = { ...osm, name: "Café Kreuzberg" };
  expect(linkMeetingPlace(otherName, spaces)).toEqual(otherName);
  const already = { ...osm, eventId: "40c3" };
  expect(linkMeetingPlace(already, spaces)).toBe(already);
});

test("met target: the event, else the space, only when this device lists it", () => {
  const events = [congress];
  expect(metTarget({ name: "40C3", eventId: "40c3", spaceId: "ccl", source: "nearby" }, events, spaces)).toEqual({ kind: "event", id: "40c3" });
  expect(metTarget({ name: "xHain", spaceId: "xhain", source: "nearby" }, events, spaces)).toEqual({ kind: "space", id: "xhain" });
  expect(metTarget({ name: "Gone", eventId: "gone", source: "nearby" }, events, spaces)).toBeNull();
  // A place saved before the link existed resolves by name and spot.
  expect(metTarget({ name: "xhain hack+makespace", latitude: 52.5132, longitude: 13.4537, source: "search" }, events, spaces)).toEqual({ kind: "space", id: "xhain" });
  expect(metTarget(null, events, spaces)).toBeNull();
});

test("picker ranking: nearby SocialHub entries first, events on now before spaces, then by distance", () => {
  const here = { latitude: 51.3961, longitude: 12.3986 };
  const hackerspaceNearby = { ...xhain, id: "nearby-space", title: "Nearby space", latitude: 51.3965, longitude: 12.3990 };
  const entries = rankMetEntries({ query: "", position: here, now: new Date(NOW), events: [congress], spaces: [xhain, ccl, hackerspaceNearby] });
  expect(entries.map((entry) => entry.place.name)).toEqual(["40C3", "CCL Leipzig", "Nearby space"]);
  expect(entries[0]).toMatchObject({ kind: "event", label: "Event · now", tier: 0 });
  // Berlin's xHain is 150 km away: not listed without a search.
  expect(entries.some((entry) => entry.place.spaceId === "xhain")).toBe(false);
  // An event that is over for hours is not suggested nearby (search still finds it).
  const over = rankMetEntries({ query: "", position: here, now: new Date("2027-01-03T00:00:00Z"), events: [congress], spaces: [] });
  expect(over).toEqual([]);
  expect(rankMetEntries({ query: "40c3", position: here, now: new Date("2027-01-03T00:00:00Z"), events: [congress], spaces: [] })).toHaveLength(1);
});

test("picker ranking: search matches name, venue and address; exact and prefix first; no position needed", () => {
  const spaces2 = [xhain, { ...xhain, id: "x2", title: "Hacker Café", latitude: 52.5, longitude: 13.4 }, ccl];
  const names = (query: string) => rankMetEntries({ query, now: new Date(NOW), events: [congress], spaces: spaces2 }).map((entry) => entry.place.name);
  expect(names("xhain")).toEqual(["xHain hack+makespace"]);
  expect(names("hack")).toEqual(["Hacker Café", "xHain hack+makespace"]);
  expect(names("40C3")).toEqual(["40C3"]);
  // The venue's name and the street find the event too.
  expect(names("ccl")).toEqual(["CCL Leipzig", "40C3"]);
  expect(names("Grünberger")).toEqual(["Hacker Café", "xHain hack+makespace"]);
  expect(names("grunberger")).toEqual(["Hacker Café", "xHain hack+makespace"]);
  expect(names("nothing like it")).toEqual([]);
  // Dummy filler, cancelled events and sub-events are never offered.
  const hidden = [{ ...congress, id: "d", dummy: true }, { ...congress, id: "c", cancelled: true }, { ...congress, id: "s", parentEventId: "40c3" }] as EventItem[];
  expect(rankMetEntries({ query: "40C3", now: new Date(NOW), events: hidden, spaces: [] })).toEqual([]);
});

test("map results come below: the one that is a listed space is dropped", () => {
  const entries = rankMetEntries({ query: "xhain", now: new Date(NOW), events: [], spaces });
  const found: MeetingPlace[] = [
    { name: "xHain hack+makespace", latitude: 52.51321, longitude: 13.45371, source: "search" },
    { name: "Café Kreuzberg", latitude: 52.51345, longitude: 13.45402, source: "search" },
  ];
  expect(dropMapDuplicates(found, entries).map((place) => place.name)).toEqual(["Café Kreuzberg"]);
  // An event's venue stays a map place of its own.
  const eventEntries = rankMetEntries({ query: "40c3", now: new Date(NOW), events: [congress], spaces: [] });
  const venue: MeetingPlace = { name: "CCL Leipzig", latitude: 51.3961, longitude: 12.3986, source: "search" };
  expect(dropMapDuplicates([venue], eventEntries)).toEqual([venue]);
});
