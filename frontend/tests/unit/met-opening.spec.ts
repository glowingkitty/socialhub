import { expect, test } from "@playwright/test";
import { metOpening } from "#lib/met-opening";
import type { EventItem, SpaceItem } from "#lib/types";

const spaces = [{ id: "xhain", title: "xHain" }] as SpaceItem[];
const events = [{ id: "camp", title: "Camp" }] as EventItem[];

test("where you met opens its space or event page, else the place in Maps", () => {
  expect(metOpening({ name: "xHain", spaceId: "xhain", source: "nearby" }, events, spaces)).toMatchObject({ label: "Open space page", onOpen: expect.any(Function) });
  expect(metOpening({ name: "Camp", eventId: "camp", source: "nearby" }, events, spaces)).toMatchObject({ label: "Open event page" });
  const gone = metOpening({ name: "Closed Space", spaceId: "gone", city: "Berlin", latitude: 52.5, longitude: 13.4, source: "nearby" }, events, spaces);
  expect(gone).toMatchObject({ label: "Open Closed Space in Maps", href: expect.stringContaining("52.5") });
  expect(metOpening({ name: "", city: "Berlin", source: "typed" }, events, spaces)).toMatchObject({ label: "Open Berlin in Maps" });
  expect(metOpening({ name: "Online", source: "typed" }, events, spaces)).toBeUndefined();
  expect(metOpening(null, events, spaces)).toBeUndefined();
});
