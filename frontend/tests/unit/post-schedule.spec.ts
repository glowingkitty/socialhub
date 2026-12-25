import { expect, test } from "@playwright/test";
import { clampScheduleTime, dayFull, defaultScheduleTime, joinLocal, scheduleCollision, splitLocal } from "../../src/lib/post-schedule";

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

test("a time near one of your posts is pointed out, never itself, with the next free time", () => {
  const now = new Date("2026-12-23T10:00:00Z");
  const posts = [
    { id: "a", at: "2026-12-23T15:00:00Z", text: "Market" },
    { id: "b", at: "2026-12-23T16:30:00Z", text: "Talk" },
    { id: "c", at: "2026-12-23T09:00:00Z", text: "Published an hour ago" },
  ];
  const at = new Date("2026-12-23T15:00:00Z");
  const hit = scheduleCollision(at, posts, now)!;
  expect(hit.closest.id).toBe("a");
  expect(hit.sameMinute).toBe(true);
  expect(hit.others).toBe(1);
  expect(hit.suggestion?.toISOString()).toBe("2026-12-23T18:30:00.000Z");
  // Moving post a: it doesn't collide with itself, only with b (90 minutes apart).
  const moved = scheduleCollision(at, posts, now, "a")!;
  expect(moved.closest.id).toBe("b");
  expect(moved.apartMinutes).toBe(90);
  expect(moved.sameMinute).toBe(false);
  // Published within the last 2 hours counts; far away nothing.
  expect(scheduleCollision(new Date("2026-12-23T10:30:00Z"), posts, now)?.closest.id).toBe("c");
  expect(scheduleCollision(new Date("2026-12-24T12:00:00Z"), posts, now)).toBeNull();
});

test("the day's limit is known when the date is picked", () => {
  const posts = Array.from({ length: 10 }, (_, n) => ({ id: `p${n}`, at: `2026-12-25T${String(8 + n).padStart(2, "0")}:00:00Z`, text: "" }));
  expect(dayFull(new Date("2026-12-25T20:00:00Z"), posts, 10)).toBe(true);
  expect(dayFull(new Date("2026-12-25T20:00:00Z"), posts, 10, "p0")).toBe(false);
  expect(dayFull(new Date("2026-12-26T08:00:00Z"), posts, 10)).toBe(false);
});
