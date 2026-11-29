import { people } from "#lib/fixtures";
import type { Person } from "#lib/types";

const action = (detail: string) => document.dispatchEvent(new CustomEvent("preview-action", { detail }));
const met: Person[] = people.filter((p) => p.connected).map((p, i) => ({ ...p, closeFriend: i % 3 === 0, privateName: i === 1 ? `${p.name} R.` : undefined }));
const ids = met.map((p) => p.id);
const onCreate = async () => { action("create"); return "preview-group"; };
const base = { people: met, onCreate, onCreated: () => action("created"), onClose: () => action("close") };
export default base;
export const variants = {
  chosen: { ...base, initial: { selected: ids.slice(0, 2) } },
  details: { ...base, initial: { step: "details", selected: ids.slice(0, 3), name: "Supper club" } },
  rejected: { ...base, initial: { step: "details", selected: ids.slice(0, 2), name: "Supper club", error: "That group name breaks the community guidelines. Try another one." } },
  empty: { ...base, people: [] },
};
