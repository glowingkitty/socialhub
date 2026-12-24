// i18n-ignore-file: preview fixture (event, space and place names are content)
import type { PlaceChooserProps } from "./PlaceChooser";
import type { EventItem, SpaceItem } from "#lib/types";

const action = (detail: unknown) => document.dispatchEvent(new CustomEvent("preview-action", { detail }));
const now = Date.now();
const at = (hours: number) => new Date(now + hours * 3_600_000).toISOString();
const xhain = { latitude: 52.5132, longitude: 13.4537 };
const event = (id: string, title: string, venue: string, extra: Partial<EventItem>): EventItem => ({
  id, title, venue, spaceId: "", date: "", time: "", image: "", description: "", category: "Meetup",
  attendees: [], going: false, address: `${venue}, Berlin`, x: 0, y: 0, ...extra,
});
const space = (id: string, title: string, category: string, extra: Partial<SpaceItem>): SpaceItem => ({
  id, title, distance: "", rating: "", image: "", description: "", category, visitors: [], saved: false,
  address: "Berlin", hours: "", x: 0, y: 0, ...extra,
});
const source = {
  now, meId: "me",
  events: [
    event("robotics", "Robotics Night", "xHain", { startsAt: at(-1), endsAt: at(2), going: true, ...xhain }),
    event("solder", "Soldering for beginners", "c-base", { startsAt: at(4), interested: true, latitude: 52.513, longitude: 13.42 }),
    event("hardware", "Open Hardware Meetup", "Motionlab", { startsAt: at(27), latitude: 52.47, longitude: 13.45 }),
  ],
  spaces: [
    space("xhain", "xHain Hack & Makespace", "Hackerspace", { visitors: ["me"], address: "Grünberger Straße 16, Friedrichshain, Berlin", ...xhain }),
    space("cbase", "c-base", "Hackerspace", { saved: true, address: "Rungestraße 20, Mitte, Berlin", latitude: 52.513, longitude: 13.42 }),
    space("motionlab", "Motionlab", "Makerspace", { address: "Bouchéstraße 12, Neukölln, Berlin", latitude: 52.47, longitude: 13.45 }),
  ],
};
const base: PlaceChooserProps = {
  open: true, purpose: "post", source,
  city: { name: "Berlin", city: "Berlin", country: "Germany", latitude: 52.52, longitude: 13.405, source: "here" },
  onPick: (choice) => action({ action: "pick", choice }), onClose: () => action({ action: "close" }),
};
export default { ...base, photoPosition: xhain };
export const variants = {
  /** No position: joined events that are on now come first. */
  noPosition: { ...base, photoPosition: undefined },
  /** The project form: no city row, free text, map search only after a tap. */
  project: { ...base, purpose: "project", allow: ["event", "space", "place", "text"], photoPosition: xhain },
};
