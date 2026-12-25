import { expect, test } from "@playwright/test";
import { isOpenNow, matchesWhen, withinDistance } from "../../src/lib/gathering-filters";
import { matchesSpaceTypes } from "../../src/lib/space-types";

const wednesday = new Date(2026, 11, 23, 15);
const at = (day: number, hour = 12) => new Date(2026, 11, day, hour).getTime();

test("when: today, tomorrow, the weekend and the rest of this week", () => {
  const days = (when: "today" | "tomorrow" | "weekend" | "week", now = wednesday) => [21, 22, 23, 24, 25, 26, 27, 28].filter((day) => matchesWhen(when, at(day), undefined, now));
  expect(days("today")).toEqual([23]);
  expect(days("tomorrow")).toEqual([24]);
  expect(days("weekend")).toEqual([26, 27]);
  expect(days("week")).toEqual([23, 24, 25, 26, 27]);
  expect(days("weekend", new Date(2026, 11, 27, 9))).toEqual([27]);
  // A camp from Monday to Thursday is on today; an unknown date never matches a day.
  expect(matchesWhen("today", at(21), at(24), wednesday)).toBe(true);
  expect(matchesWhen("today", NaN, undefined, wednesday)).toBe(false);
  expect(matchesWhen("", NaN, undefined, wednesday)).toBe(true);
});

test("distance: any without a value, never a guess without a place", () => {
  const here = { latitude: 0, longitude: 0 };
  expect(withinDistance(0, undefined, undefined, () => 99)).toBe(true);
  expect(withinDistance(10, here, here, () => 9)).toBe(true);
  expect(withinDistance(10, here, here, () => 11)).toBe(false);
  expect(withinDistance(10, here, undefined, () => 1)).toBe(false);
});

test("open now and types", () => {
  expect(isOpenNow("We 14:00-18:00", wednesday)).toBe(true);
  expect(isOpenNow("We 16:00-18:00", wednesday)).toBe(false);
  expect(isOpenNow("Open today · Community kitchen", wednesday)).toBe(false);
  expect(matchesSpaceTypes("Hack & makespace", ["Makerspace"])).toBe(true);
  expect(matchesSpaceTypes("Community garden", ["Makerspace"])).toBe(false);
  expect(matchesSpaceTypes("Bar", [])).toBe(true);
});
