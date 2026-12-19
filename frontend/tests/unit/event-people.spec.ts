import { expect, test } from "@playwright/test";
import { goingPeople, interestedPeople } from "../../src/lib/event-people";
import { demo } from "../../src/lib/demo";
import type { EventItem } from "../../src/lib/types";

const event = { id: "crafting", attendees: ["x"] } as EventItem;

test("people you met: going and interested come from their marks", () => {
  demo.peerEventMarks = { amina: [{ i: "crafting", s: "i" }], lena: [{ i: "crafting", s: "g" }, { i: "other", s: "i" }] };
  expect(interestedPeople(event)).toEqual(["amina"]);
  expect(goingPeople(event)).toEqual(["x", "lena"]);
  demo.peerEventMarks = {};
  expect(interestedPeople(event)).toEqual([]);
});
