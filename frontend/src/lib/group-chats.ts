/**
 * Group chats (docs/specs/group-chats.md): what the chat list, the chat, the "New group" dialog
 * and the group info screen share.
 *
 * Accounts: the shared core does the work (MLS commits with a fresh epoch for every add and
 * removal, the end-to-end encrypted name/photo record, the checks) through
 * `backend().chats.groups`. The public demo keeps groups in this browser (`demoGroups`).
 * Creating groups is for accounts (and the demo); guests join groups they're added to and send
 * text only. The Apple app mirrors this in `GroupChats.swift`.
 */
import { backend } from "./backend";
import type { GroupBackend } from "./backend/types";
import { relationOf } from "./circle-order";
import { demo, personById, saveDemo } from "./demo";
import { demoTagCheck } from "./interests";
import { avatarPlaceholder, avatarSrc } from "./media";
import { photoUrl, putPhoto } from "./photo-store";
import { isDemoFiller } from "./demo-filler";
import type { Conversation, GroupEvent, Message, Person } from "./types";
import type { GroupInvite, GroupInviteLink } from "./group-invite";

export const GROUP_NAME_MAX = 60;
/** Members of one group, you included (server: `limits.group_members`). */
export const GROUP_MEMBER_MAX = 100;
/** A group with a guest in it (server: `anonymous::GROUP_LIMIT`). */
export const GUEST_GROUP_MAX = 5;

export const isGroup = (chat: Conversation) => !!chat.group || chat.personIds.length > 1;
export const isGroupAdmin = (chat: Conversation, who = "me") => !!chat.group?.admins.includes(who);

/** One space between words, trimmed (the server normalizes the same way). */
export const normalizeGroupName = (name: string) => name.trim().split(/\s+/).filter(Boolean).join(" ");

/** The group's picture: its photo, else a generated avatar from its name (original, media-off safe). */
export function groupAvatar(chat: Conversation): string {
  const photo = chat.group?.photo;
  const url = photo?.startsWith("blob:") || photo?.startsWith("data:") ? photo : photoUrl(photo);
  return url || avatarPlaceholder(`group/${chat.id}`, chat.title);
}
export function chatAvatar(chat: Conversation): string {
  return isGroup(chat) ? groupAvatar(chat) : avatarSrc(personById(chat.personIds[0]));
}

/** The members you can choose from: people you've met and close friends (close friends first). */
export function groupCandidates(search: string, exclude: readonly string[] = []): Person[] {
  const real = !!backend().chats;
  const query = search.trim().toLocaleLowerCase();
  return demo.people
    .filter((person) => !isDemoFiller(person) && relationOf(person) !== "other")
    .filter((person) => !real || person.id.startsWith("acct:"))
    .filter((person) => !exclude.includes(person.id))
    .filter((person) => !query || `${person.name} ${person.privateName ?? ""} ${person.handle}`.toLocaleLowerCase().includes(query))
    .sort((a, b) => Number(!!b.closeFriend) - Number(!!a.closeFriend) || a.name.localeCompare(b.name));
}

function names(ids: readonly string[] = []) {
  const list = ids.map((id) => (id === "me" ? "you" : personById(id).name));
  return list.length > 2 ? `${list.slice(0, -1).join(", ")} and ${list.at(-1)}` : list.join(" and ");
}
/** The line shown for a group event, e.g. "Lena added Noah and you". */
export function systemText(event: GroupEvent, authorId: string): string {
  const who = authorId === "me" ? "You" : personById(authorId).name;
  switch (event.type) {
    case "created": return `${who} created the group${event.name ? ` “${event.name}”` : ""}`;
    case "added": return `${who} added ${names(event.ids)}`;
    case "removed": return `${who} removed ${names(event.ids)}`;
    case "left": return `${who} left`;
    case "renamed": return `${who} renamed the group to “${event.name ?? ""}”`;
    case "photo": return `${who} changed the group photo`;
    case "photo_removed": return `${who} removed the group photo`;
    case "admin": return event.admin ? `${who} made ${names(event.ids)} an admin` : `${who} made ${names(event.ids)} a member`;
    // The joiner's own line: members who don't know them see the name they gave.
    case "joined": {
      const known = authorId === "me" ? "You" : personById(authorId).connected ? personById(authorId).name : event.name?.trim() || personById(authorId).name;
      return `${known} joined via invite link`;
    }
  }
}
/** Chat list excerpt and banner text of a message. */
export function messagePreview(message: Message): string {
  if (message.system) return systemText(message.system, message.authorId);
  if (message.media?.length && !message.text) return mediaSummary(message.media);
  return message.attachment ? `Sent ${message.attachment}` : message.text;
}
/**
 * "Photo", "Video", "3 photos", "2 photos and a video", "Voice message (0:12)", "📎 Plan.pdf",
 * "3 files" (chat list and banners).
 */
export function mediaSummary(media: readonly { kind: "image" | "video" | "audio" | "file"; duration?: number; filename?: string }[]): string {
  const voice = media.find((m) => m.kind === "audio");
  if (voice) {
    const s = Math.round(voice.duration ?? 0);
    return `Voice message (${Math.floor(s / 60)}:${String(s % 60).padStart(2, "0")})`;
  }
  const files = media.filter((m) => m.kind === "file");
  if (files.length === media.length) return files.length === 1 ? `📎 ${files[0].filename ?? "File"}` : `${files.length} files`;
  const visual = media.filter((m) => m.kind === "image" || m.kind === "video");
  const photos = visual.filter((m) => m.kind === "image").length;
  const videos = visual.length - photos;
  const part = (n: number, one: string, many: string) => (n === 1 ? one : `${n} ${many}`);
  if (!videos) return part(photos, "Photo", "photos");
  if (!photos) return part(videos, "Video", "videos");
  return `${part(photos, "Photo", "photos")} and ${part(videos, "a video", "videos")}`.replace(/^Photo and/, "A photo and");
}

/** The backend for groups: the core for accounts, this browser for the demo. */
export function groups(): GroupBackend {
  return backend().chats?.groups ?? demoGroups;
}
/** Guests can't create groups (accounts only); the demo can. */
export const canCreateGroups = () => backend().canCreateGroups?.() ?? true;

// ---- the demo: groups kept in this browser ---------------------------------------------------

function stamp(chat: Conversation, event: GroupEvent, authorId = "me") {
  const now = new Date();
  chat.messages.push({
    id: crypto.randomUUID(), authorId, text: "", system: event,
    sentAt: now.toISOString(), time: now.toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" }),
  });
}
function demoChat(id: string) {
  const chat = demo.conversations.find((entry) => entry.id === id);
  if (!chat?.group) throw new Error("404: chat_not_found");
  return chat;
}
function demoAdmin(chat: Conversation) {
  if (!isGroupAdmin(chat)) throw new Error("403: admin_required");
}
async function checkDemoName(name: string) {
  const normalized = normalizeGroupName(name);
  if (!normalized || [...normalized].length > GROUP_NAME_MAX) throw new Error("400: invalid_group_name");
  // A local stand-in for the guidelines check, like the demo's interest tags.
  if (!demoTagCheck(normalized).ok) throw new Error("422: group_name_not_allowed");
  return normalized;
}

export const demoGroups: GroupBackend = {
  checkName: checkDemoName,
  async create(name, personIds, photo) {
    const title = await checkDemoName(name);
    if (!personIds.length) throw new Error("400: invalid_group_members");
    if (personIds.length + 1 > GROUP_MEMBER_MAX) throw new Error("400: too_many_members");
    const chat: Conversation = {
      id: `group-${crypto.randomUUID()}`, personIds: [...personIds], title, unread: 0, messages: [],
      group: { name: title, photo: photo ? await putPhoto(photo.thumb) : undefined, admins: ["me"], creatorId: "me" },
    };
    stamp(chat, { type: "created", name: title });
    demo.conversations.unshift(chat);
    saveDemo();
    return chat.id;
  },
  async add(chatId, personIds) {
    const chat = demoChat(chatId);
    demoAdmin(chat);
    const fresh = personIds.filter((id) => !chat.personIds.includes(id));
    if (chat.personIds.length + fresh.length + 1 > GROUP_MEMBER_MAX) throw new Error("400: too_many_members");
    if (!fresh.length) return;
    chat.personIds = [...chat.personIds, ...fresh];
    stamp(chat, { type: "added", ids: fresh });
    saveDemo();
  },
  async remove(chatId, personId) {
    const chat = demoChat(chatId);
    demoAdmin(chat);
    if (personId === chat.group!.creatorId) throw new Error("409: invalid_membership_change");
    chat.personIds = chat.personIds.filter((id) => id !== personId);
    chat.group!.admins = chat.group!.admins.filter((id) => id !== personId);
    stamp(chat, { type: "removed", ids: [personId] });
    saveDemo();
  },
  async leave(chatId) {
    demoChat(chatId);
    demo.conversations = demo.conversations.filter((chat) => chat.id !== chatId);
    if (demo.selectedChat === chatId) demo.selectedChat = "";
    saveDemo();
  },
  async rename(chatId, name) {
    const chat = demoChat(chatId);
    demoAdmin(chat);
    const title = await checkDemoName(name);
    chat.title = title;
    chat.group!.name = title;
    stamp(chat, { type: "renamed", name: title });
    saveDemo();
  },
  async setPhoto(chatId, photo) {
    const chat = demoChat(chatId);
    demoAdmin(chat);
    chat.group!.photo = photo ? await putPhoto(photo.thumb) : undefined;
    stamp(chat, { type: photo ? "photo" : "photo_removed" });
    saveDemo();
  },
  async setAdmin(chatId, personId, admin) {
    const chat = demoChat(chatId);
    demoAdmin(chat);
    if (!admin && personId === chat.group!.creatorId) throw new Error("409: creator_stays_admin");
    const admins = chat.group!.admins.filter((id) => id !== personId);
    chat.group!.admins = admin ? [...admins, personId] : admins;
    stamp(chat, { type: "admin", ids: [personId], admin });
    saveDemo();
  },
  // Invite links in the demo: kept with the group in this browser. A link from elsewhere opens
  // the sample group below (the demo has no server to ask).
  async inviteLink(chatId) {
    const link = demoChat(chatId).group!.inviteLink;
    return link ? { ...link, active: demoLinkActive(link) } : null;
  },
  async createInviteLink(chatId, options = {}) {
    const chat = demoChat(chatId);
    demoAdmin(chat);
    const old = chat.group!.inviteLink;
    if (old && !options.reset) return demoGroups.updateInviteLink(chatId, options);
    const days = options.expiresInDays ?? (old ? daysLeft(old) : 7);
    const link: GroupInviteLink = {
      token: randomToken(), key: randomToken(), version: (old?.version ?? 0) + 1,
      expiresAt: days ? new Date(Date.now() + days * 86_400_000).toISOString() : null,
      maxJoins: options.maxJoins ?? old?.maxJoins ?? null, joins: 0, active: true,
    };
    if (link.maxJoins === 0) link.maxJoins = null;
    chat.group!.inviteLink = link;
    saveDemo();
    return { ...link };
  },
  async updateInviteLink(chatId, options) {
    const chat = demoChat(chatId);
    demoAdmin(chat);
    const link = chat.group!.inviteLink;
    if (!link) throw new Error("404: group_link_unavailable");
    if (options.expiresInDays !== undefined) link.expiresAt = options.expiresInDays ? new Date(Date.now() + options.expiresInDays * 86_400_000).toISOString() : null;
    if (options.maxJoins !== undefined) link.maxJoins = options.maxJoins || null;
    link.active = demoLinkActive(link);
    saveDemo();
    return { ...link };
  },
  async revokeInviteLink(chatId) {
    const chat = demoChat(chatId);
    demoAdmin(chat);
    delete chat.group!.inviteLink;
    saveDemo();
  },
  async inspectInvite(invite) {
    const own = demo.conversations.find((chat) => chat.group?.inviteLink?.token === invite.token);
    if (own) {
      if (!demoLinkActive(own.group!.inviteLink!)) throw new Error(own.group!.inviteLink!.expiresAt && new Date(own.group!.inviteLink!.expiresAt) <= new Date() ? "410: group_link_expired" : "409: group_link_full");
      return { chatId: own.id, name: own.title, photo: groupAvatar(own), members: own.personIds.length + 1, member: true, full: false };
    }
    const joined = demo.conversations.find((chat) => chat.id === sampleId(invite));
    return { chatId: sampleId(invite), name: SAMPLE_GROUP, photo: "", members: (joined?.personIds.length ?? sampleMembers().length) + (joined ? 1 : 0), member: !!joined, full: false };
  },
  async joinInvite(invite, onWaiting) {
    const preview = await demoGroups.inspectInvite(invite);
    if (preview.member) return preview.chatId;
    onWaiting?.();
    const people = sampleMembers();
    const chat: Conversation = {
      id: preview.chatId, personIds: people, title: SAMPLE_GROUP, unread: 0, messages: [],
      group: { name: SAMPLE_GROUP, admins: people.slice(0, 1), creatorId: people[0] ?? "" },
    };
    stamp(chat, { type: "created", name: SAMPLE_GROUP }, people[0]);
    stamp(chat, { type: "joined", via: "link" }, "me");
    demo.conversations.unshift(chat);
    saveDemo();
    return chat.id;
  },
};

const SAMPLE_GROUP = "Climbing crew";
const sampleId = (invite: GroupInvite) => `group-link-${invite.token.slice(0, 12)}`;
const sampleMembers = () => demo.people.filter((person) => !isDemoFiller(person)).slice(0, 4).map((person) => person.id);
function randomToken() {
  const bytes = crypto.getRandomValues(new Uint8Array(32));
  return btoa(String.fromCharCode(...bytes)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}
function daysLeft(link: GroupInviteLink) {
  return link.expiresAt ? Math.max(1, Math.round((new Date(link.expiresAt).getTime() - Date.now()) / 86_400_000)) : 0;
}
function demoLinkActive(link: GroupInviteLink) {
  return (!link.expiresAt || new Date(link.expiresAt) > new Date()) && (link.maxJoins === null || link.joins < link.maxJoins);
}
