/**
 * Who among the people you met is going to or interested in an event, and who sees your own
 * marks (docs/specs/events-projects.md "Interested and who sees it"). Each person's marks reach
 * you only in their sealed card and only if you are in their audience; the server knows nothing.
 * Apple: SocialHubKit/EventMarks.swift.
 */
import { REAL_BACKEND } from "./backend";
import { demo } from "./demo";
import type { EventItem } from "./types";

export type EventAudience = "nobody" | "close" | "met";
export const EVENT_AUDIENCES: EventAudience[] = ["nobody", "met", "close"];
export const DEFAULT_EVENT_AUDIENCE: EventAudience = "met";
export type PeerMark = { i: string; s: "g" | "i" };

/** The fixtures demo's people: a few interested, so the line shows. */
const FIXTURE_MARKS: Record<string, PeerMark[]> = {
  amina: [{ i: "crafting", s: "i" }, { i: "garden-afternoon", s: "g" }],
  lena: [{ i: "crafting", s: "i" }],
  sofia: [{ i: "crafting", s: "i" }, { i: "community-supper", s: "g" }],
};

const marks = (): Record<string, PeerMark[]> => (REAL_BACKEND ? demo.peerEventMarks ?? {} : demo.peerEventMarks ?? FIXTURE_MARKS);
const unique = (ids: string[]) => [...new Set(ids)];

function peopleWith(event: EventItem, kind: PeerMark["s"]): string[] {
  return Object.entries(marks()).filter(([, list]) => list.some((mark) => mark.i === event.id && mark.s === kind)).map(([id]) => id);
}

/** People met who are going (earlier fixtures' attendees first). */
export function goingPeople(event: EventItem): string[] {
  return unique([...(event.rsvp ? event.rsvp.connectionsGoing.map((p) => p.id) : event.attendees), ...peopleWith(event, "g")]);
}

/** People met who are interested. */
export const interestedPeople = (event: EventItem): string[] => peopleWith(event, "i");

/** The own state of an event: going, interested or none. */
export function mark(event: EventItem): "going" | "interested" | null {
  return event.going ? "going" : event.interested ? "interested" : null;
}

export const eventAudience = (): EventAudience => demo.eventAudience ?? DEFAULT_EVENT_AUDIENCE;
