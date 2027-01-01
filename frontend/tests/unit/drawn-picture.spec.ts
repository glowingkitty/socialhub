import { readFileSync } from "node:fs";
import { expect, test } from "@playwright/test";
import { DRAWINGS, PEOPLE_CHOICES, THING_CHOICES, automaticPicture, drawnPictureOf, drawnPictureSvg, fourOf, type DrawnPicture } from "../../src/lib/drawn-pictures/drawn-picture";

const all = [...THING_CHOICES, ...PEOPLE_CHOICES];

test("fifty animals and things with five backgrounds, and thirty-two people", () => {
  expect(THING_CHOICES).toHaveLength(50);
  expect(PEOPLE_CHOICES).toHaveLength(32);
  for (const thing of DRAWINGS.things.all) {
    expect(new Set(thing.backgrounds).size, thing.id).toBe(5);
    for (const background of thing.backgrounds) expect(DRAWINGS.colours.background[background], background).toBeTruthy();
    expect(DRAWINGS.patterns[thing.pattern], thing.pattern).toBeTruthy();
  }
});

test("every drawing comes back from its sealed form and draws without an open colour name", () => {
  const seen = new Set<string>();
  for (const picture of all) {
    expect(drawnPictureOf(JSON.parse(JSON.stringify(picture)))).toEqual(picture);
    const svg = drawnPictureSvg(picture);
    expect(svg).not.toMatch(/@|undefined|NaN/);
    seen.add(svg);
  }
  expect(seen.size).toBe(82);
});

test("every part of the editor draws on every kind of hair", () => {
  const { rows } = DRAWINGS.people;
  const base = (PEOPLE_CHOICES[0] as { person: object }).person;
  for (const style of rows.style)
    for (const extra of rows.extras) {
      const picture = drawnPictureOf({ person: { ...base, style, extras: [extra] } });
      expect(picture, `${style} ${extra}`).not.toBeNull();
      expect(drawnPictureSvg(picture as DrawnPicture)).not.toMatch(/@|undefined|NaN/);
    }
});

test("something unknown or harmful is not drawn", () => {
  const person = (PEOPLE_CHOICES[0] as { person: object }).person;
  for (const bad of [null, 3, {}, { thing: "dragon", background: "teal" }, { thing: "owl", background: "toString" }, { thing: "owl" },
    { person: { ...person, style: "constructor" } }, { person: { ...person, cloth: "url(https://example.org)" } }, { person: { ...person, extras: ["hat"] } }, { person: { ...person, extras: "glasses" } }])
    expect(drawnPictureOf(bad), JSON.stringify(bad)).toBeNull();
});

test("four at a time, going round", () => {
  const pages = Array.from({ length: 13 }, (_, page) => fourOf(THING_CHOICES, page));
  expect(pages.every((page) => page.length === 4)).toBe(true);
  expect(new Set(pages.flat()).size).toBe(50);
});

test("the automatic drawing of a key is the one every app shows", () => {
  const file = JSON.parse(readFileSync(new URL("../../../docs/specs/generated-avatars-v2.vectors.json", import.meta.url), "utf8"));
  expect(file.vectors.length).toBeGreaterThan(15);
  for (const { key, thing, background } of file.vectors)
    expect(automaticPicture(Uint8Array.from(Buffer.from(key, "hex"))), key).toEqual({ thing, background });
});
