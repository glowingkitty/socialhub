const onClose = () => document.dispatchEvent(new CustomEvent("preview-action", { detail: "close" }));
const day = new Date(Date.now() + 5 * 86_400_000).toISOString().slice(0, 10);
const editing = {
  id: "preview-event", title: "Picnic on the field", description: "Bring something to share.", venue: "Tempelhofer Feld", spaceId: "", date: "", time: "",
  image: "", category: "", attendees: [], going: false, address: "Tempelhofer Feld, Berlin", x: 0, y: 0, own: true, audience: "public" as const,
  body: { title: "Picnic on the field", text: "Bring something to share.", starts_at: `${day}T14:00:00+01:00`, ends_at: `${day}T17:00:00+01:00`, timezone: "Europe/Berlin",
    place: { address: "Tempelhofer Feld, Berlin", label: "Tempelhofer Feld", space_id: "xhain", lat_e6: 52473000, lon_e6: 13401000 }, external: { url: "https://lu.ma/picnic" } },
};
import { events as sampleEvents } from "#lib/fixtures";
export default { onClose, preview: {} };
export const variants = {
  shared: { onClose, preview: {}, prefill: { externalUrl: "https://lu.ma/sample-meetup", title: "Sample meetup" } },
  online: { onClose, preview: { step: 1, online: true } },
  external: { onClose, preview: { step: 1, external: true } },
  invited: { onClose, preview: { step: 2, audience: "invited" } },
  editing: { onClose, event: editing, preview: {} },
  similar: { onClose, preview: { step: 2, title: "Crafting night", similar: sampleEvents.filter((e) => ["crafting", "drawing-circle"].includes(e.id)) } },
  error: { onClose, preview: { error: "Add the address where you’ll meet. Events are about meeting in person." } },
};
