import { expect, test } from "@playwright/test";
import { nameArrived } from "../../src/lib/social";
import { keepSafeDue, metPeople } from "../../src/lib/keep-safe";

const DAY = 86_400_000, now = 1_800_000_000_000;

test("asks from the third person, then stays quiet for 30 days", () => {
  expect([0, 2, 3, 40].map((met) => keepSafeDue(met, 0, now))).toEqual([false, false, true, true]);
  expect(keepSafeDue(5, now - 29 * DAY, now)).toBe(false);
  expect(keepSafeDue(5, now - 30 * DAY, now)).toBe(true);
  expect(keepSafeDue(5, now + DAY, now)).toBe(false);
});

test("only people really met count, the latest first", () => {
  const person = (id: string, connected: boolean, connectedAt?: string, dummy = false) => ({ id, connected, connectedAt, dummy });
  expect(metPeople([person("old", true, "2026-12-01"), person("sample", true, "2027-01-01", true), person("stranger", false), person("new", true, "2026-12-31")]).map(({ id }) => id))
    .toEqual(["new", "old"]);
});

test("with a real server the example people never count", () => {
  const people = [{ id: "maya", connected: true, connectedAt: "2026-12-31" }, { id: "acct:1", connected: true, connectedAt: "2026-12-30" }];
  expect(metPeople(people, true).map(({ id }) => id)).toEqual(["acct:1"]);
});

test("a name that hasn't arrived yet is known as such", () => {
  expect(nameArrived({ id: "acct:3fa2b1", name: "Someone 3fa2" })).toBe(false);
  expect(nameArrived({ id: "acct:3fa2b1", name: "Lena" })).toBe(true);
});
