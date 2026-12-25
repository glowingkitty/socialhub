import { expect, test } from "@playwright/test";
import { pictureType } from "../../src/lib/type-pictures";
import { SPACE_TYPES, spaceTypeChoices, spaceTypeLabel, storedSpaceType } from "../../src/lib/space-types";

test("eight types; a stored type outside the list stays as it is and stays choosable", () => {
  expect(SPACE_TYPES.map(({ value }) => value)).toEqual(["Makerspace", "Community centre", "Library", "Community café", "Repair café", "Community garden", "Youth and culture", "Art studio"]);
  expect(spaceTypeLabel("Hack & makespace")).toBe("Hack & makespace");
  expect(spaceTypeChoices("Hack & makespace")).toHaveLength(9);
  expect(spaceTypeChoices("library")).toHaveLength(8);
  expect(spaceTypeChoices("")).toHaveLength(8);
  expect(storedSpaceType("library")).toBe("Library");
  expect(storedSpaceType("Bar")).toBe("Bar");
  expect(SPACE_TYPES.map(({ value }) => pictureType({ category: value }))).toEqual(["tech", "community", "learning", "food", "crafts", "outdoors", "music", "crafts"]);
});
