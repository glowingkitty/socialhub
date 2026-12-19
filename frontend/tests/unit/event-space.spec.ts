import { expect, test } from "@playwright/test";
import { placeAt, placeProblem, spaceChoices } from "../../src/lib/event-space";
import type { SpaceItem } from "../../src/lib/types";

const space = (id: string, title: string, address: string, extra: Partial<SpaceItem> = {}) =>
  ({ id, title, address, city: "Berlin", x: 0, y: 0, saved: false, ...extra }) as SpaceItem;
const spaces = [
  space("a", "Art Hall", "Kunststraße 1, Berlin"),
  space("b", "Bike Shed", "Radweg 2, Berlin", { saved: true }),
  space("c", "No Address", ""),
  space("d", "Filler", "Nowhere 3", { dummy: true }),
];

test("choices: only real spaces with an address, saved first, searchable by name or address", () => {
  expect(spaceChoices(spaces, "").map((s) => s.id)).toEqual(["b", "a"]);
  expect(spaceChoices(spaces, "kunst").map((s) => s.id)).toEqual(["a"]);
  expect(spaceChoices(spaces, "bike shed").map((s) => s.id)).toEqual(["b"]);
  expect(spaceChoices(spaces, "zzz")).toEqual([]);
});

test("an event's place is its space", () => {
  const place = placeAt(space("a", "Art Hall", " Kunststraße 1, Berlin ", { latitude: 52.5, longitude: 13.4 }));
  expect(place).toEqual({ address: "Kunststraße 1, Berlin", label: "Art Hall", space_id: "a", lat_e6: 52_500_000, lon_e6: 13_400_000 });
});

test("creation rule: in-person events need an existing space, online events none", () => {
  const known = (id: string) => id === "a";
  expect(placeProblem({ place: undefined }, known)).toBe("address_required");
  expect(placeProblem({ place: { address: "Free text 1, Berlin" } }, known)).toBe("space_required");
  expect(placeProblem({ place: { address: "x", space_id: "gone" } }, known)).toBe("space_required");
  expect(placeProblem({ place: { address: "x", space_id: "a" } }, known)).toBeNull();
  expect(placeProblem({ online: { url: "https://example.org" } }, known)).toBeNull();
});
