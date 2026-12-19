import { scheduleUrl, sessions } from "../../../catalog/congress-40c3.json";
import type { ConferenceSummary, EventItem } from "./types";

export const congressId = "40c3";
const venue = "Hamburg Messe"; // i18n-ignore: conference venue name
const source = { name: "Chaos Computer Club", url: scheduleUrl };
const timezone = "Europe/Berlin";
const date = new Intl.DateTimeFormat("en-GB", { weekday: "short", day: "numeric", month: "short", timeZone: timezone });
const time = new Intl.DateTimeFormat("en-GB", { hour: "2-digit", minute: "2-digit", timeZone: timezone });
const dayKey = new Intl.DateTimeFormat("en-CA", { dateStyle: "short", timeZone: timezone });
export const conferenceDay = (startsAt: string) => dayKey.format(new Date(startsAt));

/** The demo's conference summary (the real build gets it from the server). */
const conference: ConferenceSummary = {
  id: congressId, name: "40C3: Chaos Communication Congress", shortName: "40C3", // i18n-ignore: conference names
  parentEventId: congressId, ticketRequired: true, timezone, startsOn: "2026-12-27", endsOn: "2026-12-30",
  sessionCount: sessions.length,
  source: { name: source.name, url: scheduleUrl, attribution: "Schedule data: Chaos Computer Club" }, // i18n-ignore: published attribution
};

const congress: EventItem = {
  id: congressId,
  title: "40C3: Chaos Communication Congress", // i18n-ignore: published conference title
  date: "27–30 December 2026",
  time: "Hamburg local time",
  startsAt: "2026-12-27T00:00:00+01:00",
  endsAt: "2026-12-31T00:00:00+01:00",
  description: "Model Citizens, the 40th Chaos Communication Congress.", // i18n-ignore: published conference description
  category: "Conference",
  venue,
  address: "Hamburg, Germany",
  spaceId: "",
  image: "",
  attendees: [],
  going: false,
  x: 0,
  y: 0,
  latitude: 53.5623,
  longitude: 9.9756,
  listingSource: source,
  ticketRequired: true,
  conference,
};
export const congressEvents: EventItem[] = [
  congress,
  ...sessions.map((session): EventItem => ({
    ...congress,
    id: `${congressId}-${session.id}`,
    parentEventId: congressId,
    title: session.title,
    category: "Session",
    description: "",
    startsAt: session.startsAt,
    endsAt: session.endsAt,
    date: date.format(new Date(session.startsAt)),
    time: `${time.format(new Date(session.startsAt))}–${time.format(new Date(session.endsAt))}`,
    host: session.organizer,
    venue: session.room ?? "",
    room: session.room ?? undefined,
    imported: { feedKind: "official", revision: 0, change: null, cancelled: false, pageUrl: session.url },
    address: session.room ? venue : "",
    latitude: undefined,
    longitude: undefined,
    listingSource: { ...source, url: session.url },
  })),
];
