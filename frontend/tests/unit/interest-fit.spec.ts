import { expect, test } from "@playwright/test";
import { fittingInterests, interestFit } from "../../src/lib/interest-fit";

const all = ["climbing", "hiking", "camping", "cycling", "swimming", "gym", "outdoors", "photography", "art", "ceramics", "design", "making", "board_games", "reading", "cooking", "baking", "gardening", "music"];

test("nothing chosen: every interest in its own order", () => {
  expect(fittingInterests(all, [])).toEqual(all);
});
test("chosen first, then what goes with it, the rest left out", () => {
  expect(fittingInterests(all, ["climbing"])).toEqual(["climbing", "hiking", "gym", "camping", "outdoors", "cycling", "swimming", "photography"]);
  expect(fittingInterests(all, ["climbing", "art"]).slice(0, 3)).toEqual(["climbing", "art", "hiking"]);
});
test("an interest off the list follows its closest one; an unknown kind only its own", () => {
  expect(interestFit("bread_baking", "cooking")).toBe(interestFit("baking", "cooking"));
  expect(interestFit("programming", "open_source")).toBeGreaterThan(0);
  expect(interestFit("programming", "climbing")).toBe(0);
});
