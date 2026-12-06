import { conversations, people } from "#lib/fixtures";
import { personById } from "#lib/demo";
import type { Conversation } from "#lib/types";

const action = (detail: string) => async () => { document.dispatchEvent(new CustomEvent("preview-action", { detail })); };
const makers = conversations.find((c) => c.id === "makers")!;
const asAdmin: Conversation = { ...makers, group: { name: makers.title, admins: ["marco", "me"], creatorId: "marco" } };
const asMember: Conversation = { ...makers, group: { name: makers.title, admins: ["marco"], creatorId: "marco" } };
const link = { token: "Kq3v8TzR1nWm0YpXa5cHf7Ld2Sg9Bj4Ue6Ni1Oo3PrX", key: "Zt5Gh8Jk2Lm4Nb6Vc1Xz3Qw7Er9Ty0Ui5Op8As2DfYZ", version: 1, expiresAt: new Date(Date.now() + 6.5 * 86_400_000).toISOString(), maxJoins: null, joins: 3, active: true };
const base = {
  chat: asAdmin, person: (id: string) => personById(id), candidates: people.filter((p) => p.connected && !makers.personIds.includes(p.id)),
  muted: false, onMute: () => {}, onAdd: action("add"), onRemove: action("remove"), onSetAdmin: action("admin"), onRename: action("rename"),
  onSetPhoto: action("photo"), onLeave: action("leave"), onOpenProfile: () => {}, onClose: () => {},
  inviteLink: { load: async () => link, create: async () => link, update: async () => link, revoke: action("revoke") },
};
export default base;
export const variants = {
  member: { ...base, chat: asMember },
  /** A group on the hybrid suite for every member (core `post_quantum`). */
  postQuantum: { ...base, chat: { ...asAdmin, postQuantum: true } },
  muted: { ...base, muted: true },
  add: { ...base, initial: { view: "add" } },
  leave: { ...base, chat: asMember, initial: { view: "leave" } },
  mute: { ...base, initial: { view: "mute" } },
  link: { ...base, initial: { view: "link", link } },
  linkOff: { ...base, initial: { view: "link", link: null } },
};
