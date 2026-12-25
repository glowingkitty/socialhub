import { people } from "#lib/fixtures";
const say = (detail: string) => document.dispatchEvent(new CustomEvent("preview-action", { detail }));
export default {
  groupName: "Friday Makers", members: 3, people: people.filter(({ connected }) => connected),
  onAdd: async (ids: string[]) => say(`add:${ids.length}`), onLink: () => say("link"), onDone: () => say("done"), onClose: () => say("close"),
};
export const variants = {};
export const layout = "fill";
