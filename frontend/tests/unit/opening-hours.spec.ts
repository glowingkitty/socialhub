import { expect, test } from "@playwright/test";
import { barHeight, nextOpening, parseOpeningHours } from "../../src/lib/opening-hours";
import { distanceOf, starsOf } from "../../src/lib/space-facts";

const at = (day: number, hour: number, minute = 0) => new Date(2026, 11, 20 + day, hour, minute); // 21 December 2026 is a Monday (day 1).

test("a week is read from OpenStreetMap's notation and from plain entries", () => {
  const week = parseOpeningHours("Mo-We 10:00-18:00; Fr,Su 12:00-16:30; Sa off")!;
  expect(week.map((day) => day && [day.start / 60, day.end / 60])).toEqual([[10, 18], [10, 18], [10, 18], null, [12, 16.5], null, [12, 16.5]]);
  expect(parseOpeningHours("Open community evening · Mon, 19:00–22:00")![0]).toEqual({ start: 1140, end: 1320 });
  expect(parseOpeningHours("Open Saturday · 14:00–18:00")![5]).toEqual({ start: 840, end: 1080 });
  expect(parseOpeningHours("Sa-Mo 10:00-12:00")!.map(Boolean)).toEqual([true, false, false, false, false, true, true]);
  expect(parseOpeningHours("24/7")!.every((day) => day?.end === 1440)).toBe(true);
});

test("anything that isn't clearly a week stays words, never a guess", () => {
  for (const text of [undefined, "", "Open today · Community kitchen", "Mo 10:00-12:00, 14:00-18:00", "Mo[1] 19:00-22:00", "by appointment", "Mo 25:00-26:00",
    "Mo 10:00-12:00; Mo 14:00-18:00", "PH off", "Mo off", "Sunrise-sunset", "First Monday · Mon 19:00–22:00; Tu 10:00-11:00"]) expect(parseOpeningHours(text), String(text)).toBeNull();
});

test("the next opening: now, later today, another day, past midnight", () => {
  const week = parseOpeningHours("Mo 19:00-22:00; Fr 20:00-02:00")!;
  expect(nextOpening(week, at(1, 20))).toMatchObject({ open: true, day: 0 });
  expect(nextOpening(week, at(1, 9))).toMatchObject({ open: false, day: 0, in: 0 });
  expect(nextOpening(week, at(1, 22))).toMatchObject({ open: false, day: 4, in: 4 });
  expect(nextOpening(week, at(6, 1, 30))).toMatchObject({ open: true, day: 4 });
  expect(nextOpening(week, at(6, 3))).toMatchObject({ open: false, day: 0, in: 2 });
  expect(nextOpening(parseOpeningHours("Mo 19:00-22:00")!, at(1, 23))).toMatchObject({ day: 0, in: 7 });
});

test("longer days stand higher, as on the board", () => {
  expect([null, { start: 0, end: 180 }, { start: 0, end: 300 }, { start: 0, end: 900 }].map(barHeight)).toEqual([9, 18, 24, 28]);
});

test("stars only for ratings, a distance only when it is one", () => {
  expect(starsOf({ rating: "4.8 · 213 ratings" })).toBe("4.8");
  expect(starsOf({ rating: "3 saved" })).toBeUndefined();
  expect(distanceOf({ distance: "2.1 km away" })).toBe("2.1 km");
  expect(distanceOf({ distance: "800 m" })).toBe("800 m");
  expect(distanceOf({ distance: "Berlin" })).toBeUndefined();
});
