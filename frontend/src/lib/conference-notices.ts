/**
 * Change notices for imported sessions (docs/specs/conference-schedules.md "Who is notified").
 * Stars are end-to-end encrypted, so the server cannot tell anyone. Each device compares what a
 * feed says about the sessions the person marked (Going or Interested) with the last state it
 * showed (`seen`) and announced as a browser notification (`notified`), both kept per event id on
 * this device. Pure functions; the storage wrapper is at the bottom.
 */
import type { EventItem, ImportedChange } from "./types";
import { privatePrefs } from "./secure-store";

export type NoticeKind = "cancelled" | "time" | "room" | "time_room" | "restored";
export interface ChangeNotice { eventId: string; title: string; kind: NoticeKind; revision: number; cancelled: boolean }
/** Per event id: the revision and cancellation last shown (or announced). */
export type Known = Record<string, { revision: number; cancelled: boolean }>;

const marked = (event: EventItem) => !!(event.going || event.interested);
const kindOf = (change: ImportedChange | null | undefined): NoticeKind | null =>
  change ? (change.kind === "time" || change.kind === "room" || change.kind === "time_room" || change.kind === "restored" ? change.kind : null) : null;

/** What changed on the marked imported sessions since `seen`. A session never seen before is only reported when cancelled. */
export function pendingChanges(events: readonly EventItem[], seen: Known): ChangeNotice[] {
  const notices: ChangeNotice[] = [];
  for (const event of events) {
    const info = event.imported;
    if (!info || !marked(event)) continue;
    const cancelled = !!(event.cancelled || info.cancelled);
    const known = seen[event.id];
    const base = { eventId: event.id, title: event.title, revision: info.revision, cancelled };
    if (cancelled && !known?.cancelled) notices.push({ ...base, kind: "cancelled" });
    else if (!cancelled && known && (info.revision > known.revision || known.cancelled)) {
      const kind = known.cancelled ? "restored" : kindOf(info.change);
      if (kind) notices.push({ ...base, kind });
    }
  }
  return notices;
}

/** `seen` plus the sessions not known yet, at their current state (so a later change is a change). */
export function withBaseline(events: readonly EventItem[], seen: Known): Known {
  let next = seen;
  for (const event of events) {
    if (!event.imported || seen[event.id]) continue;
    if (next === seen) next = { ...seen };
    next[event.id] = { revision: event.imported.revision, cancelled: !!(event.cancelled || event.imported.cancelled) };
  }
  return next;
}

/** The notices that were not announced yet. */
export const notAnnounced = (notices: readonly ChangeNotice[], notified: Known): ChangeNotice[] =>
  notices.filter((notice) => {
    const known = notified[notice.eventId];
    return !known || known.revision !== notice.revision || known.cancelled !== notice.cancelled;
  });

/** `known` with these notices recorded. */
export function record(known: Known, notices: readonly ChangeNotice[]): Known {
  if (!notices.length) return known;
  const next = { ...known };
  for (const notice of notices) next[notice.eventId] = { revision: notice.revision, cancelled: notice.cancelled };
  return next;
}

// ---- this device's memory ---------------------------------------------------------------------

const KEY = "socialhub.conference-notices";
interface Stored { seen: Known; notified: Known }
/** The starred session ids are private: sealed with the other private values (lib/secure-store.ts). */
const sealed: Pick<Storage, "getItem" | "setItem"> = {
  getItem: () => privatePrefs.get(KEY),
  setItem: (_key, value) => privatePrefs.set(KEY, value),
};
export function loadStored(storage: Pick<Storage, "getItem"> = sealed): Stored {
  try {
    const parsed = JSON.parse(storage.getItem(KEY) ?? "{}") as Partial<Stored>;
    return { seen: parsed.seen ?? {}, notified: parsed.notified ?? {} };
  } catch {
    return { seen: {}, notified: {} };
  }
}
export function saveStored(stored: Stored, storage: Pick<Storage, "setItem"> = sealed) {
  try { storage.setItem(KEY, JSON.stringify(stored)); } catch { /* storage full or blocked: the notice shows again */ }
}
