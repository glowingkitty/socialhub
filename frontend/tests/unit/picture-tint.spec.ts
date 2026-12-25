import { expect, test } from "@playwright/test";
import { tintOf } from "../../src/lib/picture-tint";

const pixels = (...colours: number[][]) => colours.flatMap((colour) => (colour.length === 4 ? colour : [...colour, 255]));
const contrastWithWhite = (hex: string) => {
  const [r, g, b] = [1, 3, 5].map((at) => parseInt(hex.slice(at, at + 2), 16) / 255).map((value) => (value <= .04045 ? value / 12.92 : ((value + .055) / 1.055) ** 2.4));
  return 1.05 / (.2126 * r + .7152 * g + .0722 * b + .05);
};

test("a dark picture keeps its colour", () => expect(tintOf(pixels([43, 27, 77], [43, 27, 77]))).toBe("#2b1b4d"));

test("a bright picture is darkened until white text reads well on it", () => {
  for (const colour of [[255, 255, 255], [255, 209, 102], [159, 216, 168], [255, 0, 0], [0, 0, 255]]) expect(contrastWithWhite(tintOf(pixels(colour))!), String(colour)).toBeGreaterThan(4.5);
});

test("colour counts more than grey", () => {
  const tint = tintOf(pixels([128, 128, 128], [128, 128, 128], [128, 128, 128], [160, 30, 30]))!;
  expect(parseInt(tint.slice(1, 3), 16)).toBeGreaterThan(parseInt(tint.slice(3, 5), 16) + 20);
});

test("nothing to see gives no colour", () => {
  expect(tintOf([])).toBeNull();
  expect(tintOf(pixels([255, 0, 0, 0]))).toBeNull();
});
