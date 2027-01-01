import { events } from "#lib/fixtures";
import { bigConference, bigProgramme } from "./schedule-preview-programme";
import type { EventItem, SpacePhoto } from "#lib/types";

const say = (kind: string) => (id?: string) => window.dispatchEvent(new CustomEvent("preview-action", { detail: id ? `${kind}:${id}` : kind }));
const photo = (id: string): SpacePhoto => ({ id, space_id: "xhain", source_url: "https://example.org/photo", author: "Ada", licence: "CC BY 4.0", attribution: "Ada · CC BY 4.0" });
const props = (event: Partial<EventItem> = {}) => ({
  event: { ...events[0], image: "", ...event }, sessions: [], hasConference: false, interested: [] as string[], more: [events[2]], hosts: [], query: "", mine: ["crafts"], sample: true,
  backLabel: "Events", onBack: say("back"), onPerson: say("person"), onSpace: say("space"), onEvent: say("event"),
});
export default props();
export const variants = {
  noSpace: props({ spaceId: "", venue: "Volkspark", address: "Am Friedrichshain 1, Berlin" }),
  hidden: props({ spaceId: "", address: "", addressHidden: true, latitude: undefined, longitude: undefined }),
  interested: { ...props({ attendees: [], hostId: "marco" }), interested: ["lena"] },
  photos: props({ photos: ["one", "two", "three", "four"].map(photo) }),
  /** A conference with over a thousand sessions. */
  conference: { ...props({ title: bigConference.name, spaceId: "", conference: bigConference }), sessions: bigProgramme },
  long: props({ title: "Reparaturwerkstattgemeinschaftsabend mit außergewöhnlich ausführlicher Einführungsveranstaltung", ticketRequired: true, cancelled: true }),
};
export const layout = "fill";
