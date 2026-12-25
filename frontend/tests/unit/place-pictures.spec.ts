import { expect, test } from "@playwright/test";
import { LUCIDE } from "../../src/lib/design/generated/lucide";
import { PLACE_PICTURES, placePicture } from "../../src/lib/place-pictures";

test("OpenStreetMap kinds get their map picture, unknown ones a point", () => {
  expect(placePicture("cafe")).toBe("cafe");
  expect(placePicture("fast_food")).toBe("food");
  expect(placePicture("Tram stop")).toBe("station");
  expect(placePicture("dentist")).toBe("point");
  expect(placePicture(undefined)).toBe("point");
  for (const { icon } of Object.values(PLACE_PICTURES)) expect(LUCIDE[icon]).toBeTruthy();
});
