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
import { appLock } from "./app-lock";
import { postMedia } from "./demo-post-store";
import { catalogPhotosOff, pictureSrc } from "./media";
import { spacePhotoUrl } from "./components/SpacePhotos";
import type { Post } from "./types";

const SEEN = "socialhub-event-reminders";
const LATE_MS = 15 * 60_000;
let started = false;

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

/** A small picture for the notification: the event's cover or image, else its space's photo. None
 * while app lock is on (the lock screen shows it). */
export function reminderImage(eventId: string): string | undefined {
  if (appLock.settings.enabled) return undefined;
  const event = demo.events.find((item) => item.id === eventId);
  if (!event) return undefined;
  const cover = event.cover ? postMedia({ id: event.id } as Post)[0]?.thumbnail : undefined;
  const image = cover || (event.image ? event.live ? event.image : pictureSrc(`event/${event.id}`, event.image) : undefined);
  if (image) return image;
  const space = demo.spaces.find((item) => item.id === event.spaceId);
  const photo = catalogPhotosOff ? undefined : event.photos?.[0] ?? space?.photos?.[0];
  if (photo) return spacePhotoUrl(photo);
  return space?.image ? space.live ? space.image : pictureSrc(`space/${space.id}`, space.image) : undefined;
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
        const image = reminderImage(reminder.eventId);
        const shown = new Notification(text.title, { body: text.body, tag: reminder.id, ...(image ? { icon: image, image } : {}) });
        shown.onclick = () => { window.focus(); openPanel({ kind: "event", id: reminder.eventId }); };
      } else notify([text.title, text.body].filter(Boolean).join(", "));
    }
    privatePrefs.set(SEEN, JSON.stringify([...seen].slice(-100)));
    due = planReminders(demo.events, now - LATE_MS, eventTimeText);
  }, 15_000);
}
