import { expect, test } from "@playwright/test";
import { eventDateLabel, eventTimeLabel } from "../../src/lib/gatherings";

// The date line of an event (docs/specs/events-projects.md): several days as a range, whole days without clock times.
test("an event over several days shows its days, and no times when it goes from midnight to midnight", () => {
  const zone = "Europe/Berlin";
  const line = (start: string, end: string) => [eventDateLabel(start, end, zone), eventTimeLabel(start, end, zone)];
  const congress = line("2026-12-26T23:00:00Z", "2026-12-30T23:00:00Z");
  expect(congress[0]).toMatch(/^27\s?–\s?30 Dec$/);
  expect(congress[1]).toBe("");
  const oneDay = line("2026-12-26T23:00:00Z", "2026-12-27T23:00:00Z");
  expect(oneDay[0]).toMatch(/^Sun,? 27 Dec$/);
  expect(oneDay[1]).toBe("");
  // A weekend with times keeps them, with the weekday.
  const weekend = line("2026-12-11T18:00:00Z", "2026-12-13T14:00:00Z");
  expect(weekend[0]).toMatch(/^11\s?–\s?13 Dec$/);
  expect(weekend[1]).toMatch(/^Fri \d\d:00 – Sun \d\d:00$/);
  // An evening stays as it was.
  expect(eventTimeLabel("2026-12-11T18:00:00Z", "2026-12-11T20:00:00Z")).toMatch(/^\d\d:00–\d\d:00$/);
});
