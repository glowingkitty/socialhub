/** Event reminder notification text (lib/event-reminders.ts). Apple: `Joined.reminders`. */
import { t } from "#lib/i18n";
import type { EventReminder } from "./joined";

/**
 * The short part in the title, the rest in the body (which has more room): "In 1 hour · xHain" /
 * "Dream network · 14:00–18:00", "Today 14:00 · xHain" / "Dream network". Apple: `Joined.reminders`.
 */
export function reminderText(reminder: EventReminder) {
  const when = reminder.kind === "morning" ? t("events.reminderToday", { time: reminder.time }) : t("events.reminderSoon");
  const title = reminder.place ? t("events.reminderWithPlace", { when, place: reminder.place }) : when;
  const body = reminder.interested ? t("events.reminderTodayInterested", { title: reminder.title })
    : reminder.kind === "soon" ? t("events.reminderTimes", { title: reminder.title, start: reminder.time, end: reminder.endTime })
    : reminder.title;
  return { title, body };
}
