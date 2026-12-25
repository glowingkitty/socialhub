import { spaces } from "#lib/fixtures";
import type { SpaceItem, SpacePhoto } from "#lib/types";

const say = (kind: string) => (id?: string) => window.dispatchEvent(new CustomEvent("preview-action", { detail: id ? `${kind}:${id}` : kind }));
const photo = (id: string): SpacePhoto => ({ id, space_id: "xhain", source_url: "https://example.org/photo", author: "Ada", licence: "CC BY 4.0", attribution: "Ada · CC BY 4.0" });
const props = (space: Partial<SpaceItem> = {}, section = "about") => ({
  space: { ...spaces.find(({ id }) => id === "xhain")!, image: "", ...space }, section, onSection: say("section"), events: null, communities: null, metHere: null, hosts: [], query: "", mine: [], sample: false,
  backLabel: "Spaces", onBack: say("back"), onPerson: say("person"), onEdit: say("edit"),
});
export default props();
export const variants = {
  week: props({ hours: "Mo 19:00-22:00; Fr-Sa 14:00-22:00" }),
  words: props({ hours: "Open today · Community kitchen" }),
  saved: props({ rating: "3 saved", distance: "Berlin", city: "Berlin", saved: true, live: true }),
  people: props({}, "people"),
  photos: props({ photos: ["one", "two", "three", "four"].map(photo) }, "pictures"),
};
export const layout = "fill";
