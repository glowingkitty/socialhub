import { conversations, people } from "#lib/fixtures";
import { personById } from "#lib/demo";
import type { Conversation } from "#lib/types";

const action = (detail: string) => async () => { document.dispatchEvent(new CustomEvent("preview-action", { detail })); };
const makers = conversations.find((c) => c.id === "makers")!;
const asAdmin: Conversation = { ...makers, group: { name: makers.title, admins: ["marco", "me"], creatorId: "marco" } };
const asMember: Conversation = { ...makers, group: { name: makers.title, admins: ["marco"], creatorId: "marco" } };
const base = {
  chat: asAdmin, person: (id: string) => personById(id), candidates: people.filter((p) => p.connected && !makers.personIds.includes(p.id)),
  muted: false, onMute: () => {}, onAdd: action("add"), onRemove: action("remove"), onSetAdmin: action("admin"), onRename: action("rename"),
  onSetPhoto: action("photo"), onLeave: action("leave"), onOpenProfile: () => {}, onClose: () => {},
};
export default base;
export const variants = {
  member: { ...base, chat: asMember },
  muted: { ...base, muted: true },
  add: { ...base, initial: { view: "add" } },
  leave: { ...base, chat: asMember, initial: { view: "leave" } },
  mute: { ...base, initial: { view: "mute" } },
};
