/**
 * Reminders for joined events while SocialHub is open: a browser notification when allowed, else
 * a toast. A closed tab gets none; the Apple app schedules local notifications instead.
 */
import { privatePrefs } from "./secure-store";
import { demo, notify } from "./demo";
import { backend, REAL_BACKEND } from "./backend";
import { planReminders, type EventReminder } from "./joined";
import { eventTimeText } from "./gatherings";
import { openPanel } from "./panels";
import { t } from "#lib/i18n";

const SEEN = "socialhub-event-reminders";
const LATE_MS = 15 * 60_000;
let started = false;

export function reminderText(reminder: EventReminder) {
  const params = { title: reminder.title, time: reminder.time };
  const key = reminder.interested ? "events.reminderTodayInterested" : reminder.kind === "morning" ? "events.reminderToday" : "events.reminderSoon";
  return { title: t(key, params), body: reminder.place };
}

const read = (): string[] => { try { return JSON.parse(privatePrefs.get(SEEN) ?? "[]") as string[]; } catch { return []; } };

export function startEventReminders() {
  if (started || typeof window === "undefined" || !REAL_BACKEND) return;
  started = true;
  void backend().events?.refresh().catch(() => {});
  let due: EventReminder[] = [];
  window.setInterval(() => {
    const now = Date.now();
    const seen = new Set(read());
    // What was planned a moment ago and is due now; a changed or left event drops out.
    const live = new Set(planReminders(demo.events, now - LATE_MS, eventTimeText).map((r) => `${r.id}@${r.at}`));
    for (const reminder of due) {
      const key = `${reminder.id}@${reminder.at}`;
      if (reminder.at > now || seen.has(key) || !live.has(key)) continue;
      seen.add(key);
      const text = reminderText(reminder);
      if (typeof Notification !== "undefined" && Notification.permission === "granted") {
        const shown = new Notification(text.title, { body: text.body, tag: reminder.id });
        shown.onclick = () => { window.focus(); openPanel({ kind: "event", id: reminder.eventId }); };
      } else notify([text.title, text.body].filter(Boolean).join(", "));
    }
    privatePrefs.set(SEEN, JSON.stringify([...seen].slice(-100)));
    due = planReminders(demo.events, now - LATE_MS, eventTimeText);
  }, 15_000);
}
