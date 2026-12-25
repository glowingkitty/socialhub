import { expect, test } from "@playwright/test";
import { placeRef, placeRows, placeSections } from "../../src/lib/place-choices";
import type { EventItem, SpaceItem } from "../../src/lib/types";

const space = (id: string, title: string, extra: Partial<SpaceItem> = {}): SpaceItem => ({
  id, title, distance: "", rating: "", image: "", description: "", category: "Hackerspace", visitors: [], saved: false,
  address: "Somewhere, Berlin", hours: "", x: 0, y: 0, ...extra,
});
const event = (id: string, title: string, extra: Partial<EventItem> = {}): EventItem => ({
  id, title, venue: "Hall", spaceId: "", date: "", time: "", image: "", description: "", category: "Meetup",
  attendees: [], going: false, address: "Berlin", x: 0, y: 0, ...extra,
});
const now = Date.parse("2026-12-27T15:00:00Z");
const at = (hours: number) => new Date(now + hours * 3_600_000).toISOString();
const xhain = { latitude: 52.5132, longitude: 13.4537 };
const far = { latitude: 52.4, longitude: 13.3 };

test("the event on now at your position comes first, then the space you are in", () => {
  const sections = placeSections("", {
    now, here: xhain, meId: "me",
    events: [
      event("later", "Later Talk", { startsAt: at(48), ...xhain }),
      event("elsewhere", "Elsewhere Now", { startsAt: at(-1), endsAt: at(1), ...far }),
      event("here", "Robotics Night", { startsAt: at(-1), endsAt: at(2), ...xhain }),
    ],
    spaces: [space("cbase", "c-base", { saved: true, ...far }), space("xhain", "xHain", xhain)],
    places: [{ id: "p1", name: "Kiezbäckerei", kind: "bakery", distance: 20, source: "nearby" }],
    city: { name: "Berlin", city: "Berlin", country: "Germany", source: "here" },
  });
  expect(sections.here.map((row) => row.key)).toEqual(["e:here", "s:xhain"]);
  expect(sections.here[0].live).toBe(true);
  expect(sections.events.map((row) => row.key)).toEqual(["e:elsewhere", "e:later"]);
  expect(sections.spaces.map((row) => row.key)).toEqual(["s:cbase"]);
  expect(sections.city?.choice).toMatchObject({ kind: "city" });
  // Other places always last.
  expect(placeRows(sections).at(-1)?.key).toBe("p:p1");
});

test("several events at once: yours first, then the others now, then soon", () => {
  const { here, events } = placeSections("", {
    now, here: xhain, meId: "me", limit: 10, spaces: [],
    events: [
      event("soon", "Soon", { startsAt: at(2), ...xhain }),
      event("other", "Other Now", { startsAt: at(-1), endsAt: at(1), ...xhain }),
      event("mine", "Mine Now", { startsAt: at(-1), endsAt: at(1), going: true, ...xhain }),
      event("saved", "Saved Elsewhere Now", { startsAt: at(-1), endsAt: at(1), interested: true, ...far }),
      event("away", "Away Now", { startsAt: at(-1), endsAt: at(1), ...far }),
    ],
  });
  expect(here.map((row) => row.key)).toEqual(["e:mine", "e:other"]);
  expect(events.map((row) => row.key)).toEqual(["e:saved", "e:away", "e:soon"]);
});

test("without your position, events you joined that are on now come first", () => {
  const { here, events } = placeSections("", {
    now, meId: "me", spaces: [space("xhain", "xHain", xhain)],
    events: [event("other", "Other Now", { startsAt: at(-1), endsAt: at(1) }), event("mine", "Mine Now", { startsAt: at(-1), endsAt: at(1), going: true })],
  });
  expect(here.map((row) => row.key)).toEqual(["e:mine"]);
  expect(events.map((row) => row.key)).toEqual(["e:other"]);
});

test("typing filters every section; ended events only when searched for; nothing else is offered", () => {
  const data = {
    now, meId: "me",
    events: [event("past", "Robot Party", { startsAt: at(-30) }), event("next", "Robot Talk", { startsAt: at(30) })],
    spaces: [space("lab", "Robo Lab"), space("cafe", "Café")],
    places: [{ id: "p", name: "Robotics shop", source: "search" as const }, { id: "q", name: "Bakery", source: "search" as const }],
  };
  expect(placeSections("", data).events.map((row) => row.key)).toEqual(["e:next"]);
  const found = placeSections("rob", data);
  expect(placeRows(found).map((row) => row.key)).toEqual(["e:next", "e:past", "s:lab", "p:p"]);
});

test("the allowed kinds limit the rows; a project offers no city", () => {
  const sections = placeSections("", {
    now, allow: ["event", "space", "place"], events: [], spaces: [space("lab", "Lab")],
    city: { name: "Berlin", city: "Berlin", source: "here" }, places: [{ id: "p", name: "Shop", source: "search" }],
  });
  expect(sections.city).toBeUndefined();
  expect(placeRows(sections).map((row) => row.key)).toEqual(["s:lab", "p:p"]);
});

test("the post's place_ref: links only for public events and spaces, never a URL", () => {
  const { events } = placeSections("", { now, spaces: [], events: [event("e", "Open", { startsAt: at(1) }), event("m", "Members", { startsAt: at(2), audience: "met" })] });
  expect(placeRef(events[0].choice)).toMatchObject({ kind: "event", id: "e", name: "Open", public: true });
  expect(placeRef(events[1].choice)).toMatchObject({ kind: "event", id: "m", public: false });
  expect(placeRef({ kind: "place", place: { name: "Kiezbäckerei", city: "Berlin", source: "search" } })).toEqual({ kind: "place", name: "Kiezbäckerei", city: "Berlin", public: false });
  expect(JSON.stringify(placeRef(events[0].choice))).not.toContain("http");
});

test("the typed words are offered only when asked for, always last, as a place without coordinates", () => {
  const data = { now, events: [], spaces: [space("lab", "My kitchen lab")] };
  expect(placeSections("my kitchen", data).text).toBeUndefined();
  const allow = ["event", "space", "place", "text"] as const;
  expect(placeSections("  ", { ...data, allow }).text).toBeUndefined();
  const rows = placeRows(placeSections(" my kitchen ", { ...data, allow }));
  expect(rows.map((row) => row.key)).toEqual(["s:lab", "text"]);
  expect(rows[1].choice).toEqual({ kind: "place", place: { name: "my kitchen", source: "typed" } });
});

test("a space that is also on the map is listed once, as the space with the map's city", () => {
  const venue = { id: "p1", name: "xHain", kind: "hackerspace", city: "Berlin", country: "Germany", latitude: 52.51325, longitude: 13.45375, source: "nearby" as const };
  const elsewhere = { ...venue, id: "p2", ...far };
  const sections = placeSections("", { now, here: xhain, events: [], spaces: [space("xhain", "xHain", xhain)], places: [venue, elsewhere] });
  // The same name far away is another place and stays.
  expect(placeRows(sections).map((row) => row.key)).toEqual(["s:xhain", "p:p2"]);
  expect(sections.here[0].choice.place).toMatchObject({ name: "xHain", city: "Berlin", ...xhain });
});
