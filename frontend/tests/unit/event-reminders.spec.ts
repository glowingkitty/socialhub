import { expect, test } from "@playwright/test";
import { reminderText } from "../../src/lib/event-reminders";
import type { EventReminder } from "../../src/lib/joined";

const base: EventReminder = { id: "r", eventId: "e", kind: "soon", at: 0, title: "Dream network", time: "14:00", endTime: "18:00",
  place: "xHain hack+makespace", interested: false };

test("reminders keep the short part in the title and the event with its times in the body", () => {
  expect(reminderText(base)).toEqual({ title: "In 1 hour · xHain hack+makespace", body: "Dream network · 14:00–18:00" });
  expect(reminderText({ ...base, kind: "morning" })).toEqual({ title: "Today 14:00 · xHain hack+makespace", body: "Dream network" });
  expect(reminderText({ ...base, kind: "morning", interested: true }))
    .toEqual({ title: "Today 14:00 · xHain hack+makespace", body: "If you want to go: Dream network" });
  expect(reminderText({ ...base, place: "" }).title).toBe("In 1 hour");
});
