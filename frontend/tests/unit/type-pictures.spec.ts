import { expect, test } from "@playwright/test";
import { PICTURE_TYPES, pictureType, typePictureSrc } from "../../src/lib/type-pictures";

test("a stored type decides the picture, also an old one", () => {
  const types = { Makerspace: "tech", "Community centre": "community", Library: "learning", "Community café": "food", "Repair café": "crafts",
    "Community garden": "outdoors", "Youth and culture": "music", "Art studio": "crafts", Hackerspace: "tech", "Fab lab": "tech", "Queer centre": "community", Party: "community" };
  for (const [category, type] of Object.entries(types)) expect(pictureType({ category }), category).toBe(type);
});

test("without a telling type the first telling tag decides", () => {
  expect(pictureType({ category: "Meetup", interests: ["climbing", "board_games"] })).toBe("outdoors");
  expect(pictureType({ category: "", interests: ["custom:something"] })).toBe("community");
  expect(pictureType({})).toBe("community");
});

test("the drawn pictures load nothing", () => {
  expect(PICTURE_TYPES).toHaveLength(8);
  for (const type of PICTURE_TYPES) expect(decodeURIComponent(typePictureSrc(type))).not.toMatch(/href|url\(/);
});
