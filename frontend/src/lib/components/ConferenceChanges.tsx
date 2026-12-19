import { useEffect } from "react";
import { demo } from "#lib/demo";
import { sessionCache } from "#lib/conference-cache";
import { congressEvents } from "#lib/conference-schedule";
import { loadStored, notAnnounced, pendingChanges, record, saveStored, withBaseline, type ChangeNotice } from "#lib/conference-notices";
import { t } from "#lib/i18n";
import { changed, useStore } from "#lib/store";
import type { EventItem } from "#lib/types";
import "./ConferenceChanges.css";

/** "Moved to Mon, Dec 28 10:00–11:00", "Room changed to Hall B", "Cancelled" (the session as it is now). */
export function changeText(event: EventItem, notice: ChangeNotice): string {
  const time = [event.date, event.time].filter(Boolean).join(" ");
  const room = event.room || event.venue || t("events.roomPending");
  switch (notice.kind) {
    case "cancelled": return t("events.changeCancelled");
    case "time": return t("events.changeMoved", { time });
    case "room": return t("events.changeRoom", { room });
    case "time_room": return t("events.changeMovedRoom", { time, room });
    case "restored": return t("events.changeRestored");
  }
}

/**
 * The changes feeds made to the sessions this person marked, since this device last showed them
 * (conference-notices.ts). Also announces each new one once as a browser notification when the
 * browser already allows notifications. Apple: ConferenceChanges.swift.
 */
let stored = loadStored();
function update(next: typeof stored) {
  stored = next;
  saveStored(next);
  changed();
}
const importedEvents = () => {
  const events = new Map<string, EventItem>();
  for (const event of [...demo.events, ...congressEvents, ...sessionCache.values()]) if (event.imported) events.set(event.id, event);
  return events;
};

export function useConferenceChanges(): { notices: ChangeNotice[]; events: Map<string, EventItem>; dismiss: (notice: ChangeNotice) => void } {
  useStore();
  const events = importedEvents();
  const all = [...events.values()];
  const notices = pendingChanges(all, stored.seen);
  const signature = `${all.map((event) => `${event.id}:${event.imported!.revision}:${event.cancelled ? 1 : 0}`).join(",")}|${notices.length}`;
  useEffect(() => {
    // Read the memory again: another instance may have announced these already.
    const current = importedEvents();
    const list = [...current.values()];
    const fresh = notAnnounced(pendingChanges(list, stored.seen), stored.notified);
    const seen = withBaseline(list, stored.seen);
    if (seen === stored.seen && !fresh.length) return;
    update({ seen, notified: record(stored.notified, fresh) });
    if (typeof Notification !== "undefined" && Notification.permission === "granted") {
      for (const notice of fresh) {
        const event = current.get(notice.eventId);
        if (event) new Notification(t("events.changeNotificationTitle"), { body: t("events.changeLine", { title: notice.title, change: changeText(event, notice) }), tag: `conference-${notice.eventId}` });
      }
    }
  }, [signature]);
  const dismiss = (notice: ChangeNotice) => update({ ...stored, seen: record(stored.seen, [notice]) });
  return { notices, events, dismiss };
}

/** The notice on one session page, or (without `eventId`) every pending one as a list that opens the session. */
export default function ConferenceChanges({ eventId, onOpen }: { eventId?: string; onOpen?: (id: string) => void }) {
  const { notices, events, dismiss } = useConferenceChanges();
  const shown = notices.filter((notice) => !eventId || notice.eventId === eventId);
  if (!shown.length) return null;
  return (
    <section className="conference-changes" aria-label={t("events.changesHeading")} data-component="ConferenceChanges">
      {!eventId && <h2>{t("events.changesHeading")}</h2>}
      <ul>
        {shown.map((notice) => {
          const event = events.get(notice.eventId);
          const text = event ? changeText(event, notice) : "";
          return (
            <li key={notice.eventId} role="status">
              {eventId || !onOpen
                ? <span>{text}</span>
                : <button type="button" onClick={() => onOpen(notice.eventId)}>{t("events.changeLine", { title: notice.title, change: text })}</button>}
              <button type="button" className="conference-changes-dismiss" onClick={() => dismiss(notice)}>{t("events.changeDismiss")}</button>
            </li>
          );
        })}
      </ul>
    </section>
  );
}
