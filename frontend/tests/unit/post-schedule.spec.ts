import { expect, test } from "@playwright/test";
import { clampScheduleTime, defaultScheduleTime, joinLocal, splitLocal } from "../../src/lib/post-schedule";

test("the first suggestion is the next full hour at least an hour away", () => {
  const at = defaultScheduleTime(new Date(2026, 11, 23, 14, 20));
  expect(splitLocal(at)).toEqual({ date: "2026-12-23", time: "16:00" });
  expect(splitLocal(defaultScheduleTime(new Date(2026, 11, 23, 14, 0)))).toEqual({ date: "2026-12-23", time: "15:00" });
});

test("date and time round-trip in local time; only the next 30 days are accepted", () => {
  const now = new Date(2026, 11, 23, 14, 0);
  const friday = joinLocal({ date: "2026-12-25", time: "15:00" })!;
  expect(splitLocal(friday)).toEqual({ date: "2026-12-25", time: "15:00" });
  expect(clampScheduleTime(friday, now)).toEqual(friday);
  expect(clampScheduleTime(new Date(now.getTime() + 30_000), now)).toBeNull();
  expect(clampScheduleTime(joinLocal({ date: "2027-02-01", time: "10:00" })!, now)).toBeNull();
  expect(joinLocal({ date: "", time: "10:00" })).toBeNull();
});
