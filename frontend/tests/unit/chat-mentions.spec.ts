import { expect, test } from "@playwright/test";
import { insertMention, mentionCandidates, mentionParts, mentionQuery, mentionsInText } from "../../src/lib/chat-mentions";
import type { EventItem, SpaceItem } from "../../src/lib/types";

const space = (id: string, title: string, extra: Partial<SpaceItem> = {}): SpaceItem => ({
  id, title, distance: "", rating: "", image: "", description: "", category: "Space", visitors: [], saved: false,
  address: "Somewhere, Berlin", hours: "", x: 0, y: 0, ...extra,
});
const event = (id: string, title: string, extra: Partial<EventItem> = {}): EventItem => ({
  id, title, venue: "Hall", spaceId: "", date: "", time: "", image: "", description: "", category: "Meetup",
  attendees: [], going: false, address: "Berlin", x: 0, y: 0, ...extra,
});
const now = Date.parse("2026-12-06T12:00:00Z");

test("the @query is found only at a word start and before a line break", () => {
  expect(mentionQuery("Come to @Gar", 12)).toEqual({ start: 8, query: "Gar" });
  expect(mentionQuery("@", 1)).toEqual({ start: 0, query: "" });
  expect(mentionQuery("a@b", 3)).toBeNull();
  expect(mentionQuery("@Gar\nden", 8)).toBeNull();
  expect(mentionQuery("@ x", 3)).toBeNull();
  expect(mentionQuery("@Garden ", 8, ["Garden"])).toBeNull();
  expect(mentionQuery("@Garden C", 9, ["Garden"])).toBeNull();
  expect(mentionQuery("@Garden C", 9)).toEqual({ start: 0, query: "Garden C" });
  expect(insertMention("Come to @Gar later", 8, 12, "Garden")).toEqual({ text: "Come to @Garden later", caret: 16 });
});

test("yours first, then name matches, nearer first; past events last", () => {
  const here = { latitude: 52.5, longitude: 13.4 };
  const { spaces, events } = mentionCandidates("", {
    meId: "me", here, now, limit: 10,
    spaces: [
      space("far", "Alpha Far", { latitude: 48.1, longitude: 11.5 }),
      space("near", "Beta Near", { latitude: 52.5, longitude: 13.41 }),
      space("saved", "Zeta Saved", { saved: true }),
      space("visited", "Yota Visited", { visitors: ["me"] }),
      space("filler", "Filler", { dummy: true }),
    ],
    events: [
      event("past", "Past Party", { startsAt: "2026-11-01T18:00:00Z" }),
      event("later", "Later Talk", { startsAt: "2026-12-20T18:00:00Z" }),
      event("soon", "Soon Talk", { startsAt: "2026-12-08T18:00:00Z" }),
      event("going", "Going Gig", { startsAt: "2026-12-30T18:00:00Z", going: true }),
    ],
  });
  expect(spaces.map((c) => c.mention.id)).toEqual(["visited", "saved", "near", "far"]);
  expect(spaces.slice(0, 2).map((c) => c.badge).sort()).toEqual(["Been there", "Saved"]);
  expect(events.map((c) => c.mention.id)).toEqual(["going", "soon", "later", "past"]);
  expect(events.at(-1)?.badge).toBe("Ended");
});

test("filtering ranks name starts over words over other fields", () => {
  const { spaces } = mentionCandidates("gar", {
    meId: "me", now, spaces: [space("venue", "Library", { address: "Garden Road, Berlin" }), space("word", "Community Garden"), space("start", "Garage Lab")], events: [],
  });
  expect(spaces.map((c) => c.mention.id)).toEqual(["start", "word", "venue"]);
});

test("mentions are kept only while named, and split the text for the bubble", () => {
  const studio = { kind: "space" as const, id: "s", name: "Studio" };
  const studioCafe = { kind: "space" as const, id: "c", name: "Studio Café" };
  expect(mentionsInText("Meet at @Studio Café", [studio, studioCafe, studioCafe])).toEqual([studio, studioCafe]);
  expect(mentionsInText("nothing", [studio])).toEqual([]);
  expect(mentionParts("Meet at @Studio Café today", [studio, studioCafe])).toEqual([
    { text: "Meet at " }, { text: "@Studio Café", mention: studioCafe }, { text: " today" },
  ]);
});
