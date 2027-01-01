import { congressEvents } from "#lib/conference-schedule";
import { bigConference, bigProgramme } from "./schedule-preview-programme";
import type { EventItem } from "#lib/types";

const [parent, ...sessions] = congressEvents;
const onOpen = (id: string) => window.dispatchEvent(new CustomEvent("schedule-preview-select", { detail: id }));

/** A sample programme with a cancelled session and one without a room. */
const first = sessions.find((session) => session.startsAt?.startsWith("2026-12-27")) as EventItem;
const changed: EventItem[] = [
  { ...first, id: "preview-cancelled", title: "Cancelled sample talk", cancelled: true, room: "Hall A", venue: "Hall A" },
  { ...first, id: "preview-no-room", title: "Sample talk without a room", room: undefined, venue: "" },
  { ...first, id: "preview-room", title: "Sample talk in Hall B", room: "Hall B", venue: "Hall B", ticketRequired: false },
];

export default {
  sessions: sessions,
  conference: parent.conference,
  onOpen,
};

export const variants = {
  locked: { sessions, conference: parent.conference, locked: true, onOpen },
  /** As many sessions as a real congress, with very long words. */
  big: { sessions: bigProgramme, conference: bigConference, onOpen },
  /** The first evening of it: most is over, some of it runs. */
  evening: { sessions: bigProgramme, conference: bigConference, now: Date.parse("2026-12-27T19:02:00Z"), onOpen },
  states: { sessions: [...changed, ...sessions.filter((session) => session.startsAt?.startsWith("2026-12-27")).slice(0, 2)], conference: parent.conference, onOpen },
};
