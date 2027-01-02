import { people } from "#lib/fixtures";
import type { Person } from "#lib/types";

const action = (detail: string) => document.dispatchEvent(new CustomEvent("preview-action", { detail }));
const met: Person[] = people.filter((p) => p.connected).map((p, i) => ({ ...p, closeFriend: i % 3 === 0, privateName: i === 1 ? `${p.name} R.` : undefined }));
const ids = met.map((p) => p.id);
const onCreate = async () => { action("create"); return "preview-group"; };
const base = { people: met, recent: met.slice(0, 4), onCreate, onCreated: () => action("created"), onClose: () => action("close") };
export default base;
export const variants = {
  named: { ...base, initial: { name: "Supper club" } },
  invite: { ...base, initial: { step: "people", name: "Supper club" } },
  chosen: { ...base, initial: { step: "people", name: "Supper club", selected: ids.slice(0, 2) } },
  guest: { ...base, max: 5, limited: true, initial: { step: "people", name: "Supper club", selected: ids.slice(0, 4) } },
  rejected: { ...base, initial: { name: "Supper club", error: "That group name breaks the community guidelines. Try another one." } },
  noRecent: { ...base, recent: [], initial: { step: "people", name: "Supper club" } },
};
