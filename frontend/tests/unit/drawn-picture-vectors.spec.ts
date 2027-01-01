// docs/specs/drawn-pictures.vectors.json: the layers and colours of every drawing and of every
// editor part, which the Apple app's own port is checked against (DrawnPictureTests.swift).
// After a wanted change of the art: DRAWN_VECTORS=write, then look at both apps.
import { readFileSync, writeFileSync } from "node:fs";
import { expect, test } from "@playwright/test";
import { DRAWINGS, PEOPLE_CHOICES, THING_CHOICES, personColours, personShapes, type DrawnPerson, type DrawnPicture } from "../../src/lib/drawn-pictures/drawn-picture";

const file = new URL("../../../docs/specs/drawn-pictures.vectors.json", import.meta.url);

test("the shared layers are the web's", () => {
  const { person } = PEOPLE_CHOICES[0] as { person: DrawnPerson };
  const { hair: _none, ...hairless } = person;
  const { rows } = DRAWINGS.people;
  const parts: DrawnPicture[] = [
    ...rows.style.flatMap((style) => [{ person: { ...person, style, extras: [] } }, { person: { ...person, style, extras: [...rows.extras] } }]),
    ...rows.extras.map((extra) => ({ person: { ...person, extras: [extra] } })),
    ...rows.hair.map((hair) => ({ person: { ...person, hair } })),
    ...rows.skin.map((skin) => ({ person: { ...person, skin } })),
    ...Object.keys(DRAWINGS.people.wear).map((wear) => ({ person: { ...person, wear } })),
    { person: { ...hairless, extras: ["beard"] } },
    { person: hairless },
  ];
  const lines = [...THING_CHOICES, ...PEOPLE_CHOICES, ...parts].map((picture) => {
    const shapes = "person" in picture ? personShapes(picture.person) : DRAWINGS.things.all.find((thing) => thing.id === picture.thing)!.shapes;
    const colours = "person" in picture ? personColours(picture.person) : {};
    const colour = (value?: string) => (value ? colours[value] ?? value : "-");
    return JSON.stringify({ ...picture, layers: shapes.map((shape) => `${colour(shape.fill)} ${colour(shape.stroke)}`) });
  });
  const text = `[\n${lines.join(",\n")}\n]\n`;
  if (process.env.DRAWN_VECTORS === "write") writeFileSync(file, text);
  expect(readFileSync(file, "utf8")).toBe(text);
});
