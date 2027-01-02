import { messagePlace } from "./chat-place";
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
import { disappearingSystemText } from "./disappearing";
import { voicePreview } from "./voice-preview";
export { voiceClock, voicePreview } from "./voice-preview";
import { backend } from "./backend";
import type { GroupBackend } from "./backend/types";
import { relationOf } from "./circle-order";
import { demo, personById, saveDemo } from "./demo";
import { demoTagCheck } from "./interests";
import { avatarPlaceholder, avatarSrc } from "./media";
import { photoUrl, putPhoto } from "./photo-store";
import { isDemoFiller } from "./demo-filler";
import type { Conversation, GroupEvent, Message, Person } from "./types";
import { t, type MessageKey } from "./i18n";
import { formatTime } from "./i18n/format";
import { planLimits } from "./plan-limits";
import { DEFAULT_EXPIRY_DAYS, type GroupInvite, type GroupInviteLink } from "./group-invite";

export const GROUP_NAME_MAX = 60;
/** Members of one group, you included (server: `limits.group_members`). */
export const GROUP_MEMBER_MAX = 20;
/** The size of a group: its own where that follows a plan, else the one for all. */
export const groupMax = (group?: { capacity?: number }) => group?.capacity ?? GROUP_MEMBER_MAX;
/** Most people in a group this person starts. */
export const startGroupMax = () => planLimits.value.groupMembers ?? GROUP_MEMBER_MAX;
/** "Group is full (20/20)". */
export const groupFullText = (members = GROUP_MEMBER_MAX, max = GROUP_MEMBER_MAX) => t("groups.full", { count: members, max });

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
/**
 * The people you most recently chatted with one to one (local chat data, newest first), who can be
 * invited to a group: the first `limit` (4) shown under "Invite people" (owner, 5 Dec 2026).
 */
export function recentGroupCandidates(limit = 4): Person[] {
  const allowed = new Map(groupCandidates("").map((person) => [person.id, person]));
  const stamp = (chat: Conversation) => {
    const last = chat.messages.at(-1);
    const at = last?.sentAt ? Date.parse(last.sentAt) : NaN;
    return Number.isFinite(at) ? at : -1;
  };
  // Newest chats first (the list's own order when there's no time); one-to-one chats before groups.
  const chats = demo.conversations
    .map((chat, index) => ({ chat, index }))
    .sort((a, b) => stamp(b.chat) - stamp(a.chat) || Number(isGroup(a.chat)) - Number(isGroup(b.chat)) || a.index - b.index);
  const out: Person[] = [];
  for (const { chat } of chats) {
    for (const id of chat.personIds) {
      const person = allowed.get(id);
      if (person && !out.includes(person)) out.push(person);
      if (out.length === limit) return out;
    }
  }
  // Fewer chats than that: the rest of your people (close friends first) fill the list.
  for (const person of allowed.values()) {
    if (out.length === limit) break;
    if (!out.includes(person)) out.push(person);
  }
  return out;
}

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
  const list = ids.map((id) => (id === "me" ? t("groups.youObject") : personById(id).name));
  if (list.length < 2) return list.join("");
  return t("groups.namesAnd", { rest: list.slice(0, -1).join(", "), last: list.at(-1)! });
}
/** One system line: the "You …" message for your own action, else the one with the name. */
function line(me: boolean, name: string, own: MessageKey, other: MessageKey, values: Record<string, string> = {}): string {
  const say = t as unknown as (key: MessageKey, values?: Record<string, string>) => string;
  return me ? say(own, values) : say(other, { ...values, name });
}
/** The line shown for a group event, e.g. "Lena added Noah and you". */
export function systemText(event: GroupEvent, authorId: string): string {
  const me = authorId === "me";
  const who = me ? "" : personById(authorId).name;
  switch (event.type) {
    case "created": return event.name
      ? line(me, who, "groups.sysCreatedNamedYou", "groups.sysCreatedNamed", { group: event.name })
      : line(me, who, "groups.sysCreatedYou", "groups.sysCreated");
    case "added": return line(me, who, "groups.sysAddedYou", "groups.sysAdded", { people: names(event.ids) });
    case "removed": return line(me, who, "groups.sysRemovedYou", "groups.sysRemoved", { people: names(event.ids) });
    case "left": return line(me, who, "groups.sysLeftYou", "groups.sysLeft");
    case "renamed": return line(me, who, "groups.sysRenamedYou", "groups.sysRenamed", { group: event.name ?? "" });
    case "photo": return line(me, who, "groups.sysPhotoYou", "groups.sysPhoto");
    case "photo_removed": return line(me, who, "groups.sysPhotoRemovedYou", "groups.sysPhotoRemoved");
    case "cleared": return line(me, who, "groups.sysClearedYou", "groups.sysCleared");
    case "admin": return event.admin
      ? line(me, who, "groups.sysMadeAdminYou", "groups.sysMadeAdmin", { people: names(event.ids) })
      : line(me, who, "groups.sysMadeMemberYou", "groups.sysMadeMember", { people: names(event.ids) });
    // The joiner's own line: members who don't know them see the name they gave.
    case "joined": {
      const known = me ? "" : personById(authorId).connected ? personById(authorId).name : event.name?.trim() || personById(authorId).name;
      return line(me, known, "groups.sysJoinedYou", "groups.sysJoined");
    }
    // Disappearing messages (docs/specs/disappearing-messages.md), in one-to-one chats too.
    case "timer": return disappearingSystemText(me ? null : who, event.seconds);
  }
}
/** Chat list excerpt and banner text of a message. */
/**
 * The chat list's line for a message. A voice message shows its transcript (the sender's, sent
 * encrypted with the audio, else `transcript`, this account's saved fallback; never fetched from a
 * server in the clear): "🎤 0:07 · Hey, are we still meeting…", else "Voice message · 0:07".
 */
export function messagePreview(message: Message, transcript?: string | null): string {
  if (message.system) return systemText(message.system, message.authorId);
  if (message.copiesDiffer) return `⚠️ ${t("chats.copiesDifferShort")}`;
  if (message.deleted) return `🗑 ${t("chats.messageDeleted")}`;
  const place = messagePlace(message);
  if (place) return place.name;
  // A shared post, event, space or project (docs/specs/chat-shared-items.md): never the bare link.
  // Only the sender's snapshot is used (author, name), nothing of a post's content.
  const shared = message.shared;
  if (shared?.kind === "post") return `📝 ${shared.author ? t("sharing.previewPost", { name: shared.author }) : t("sharing.previewPostUnnamed")}`;
  if (shared?.name) return `${shared.kind === "event" ? "📅" : shared.kind === "project" ? "🛠" : "📍"} ${shared.name}`;
  const media = message.media ?? [];
  const icons = [
    media.some((item) => item.kind === "image") && "📷",
    media.some((item) => item.kind === "video") && "🎥",
    (message.attachment || media.some((item) => item.kind === "file")) && "📎",
  ].filter(Boolean);
  if (!icons.length) return message.text || (media.length ? mediaSummary(media, transcript) : "");
  const summary = message.text.trim() || message.attachment
    || mediaSummary(media.filter((item) => item.kind !== "audio")).replace(/^📎 /, "");
  return `${icons.join(" ")} ${summary}`;
}
/**
 * "Photo", "Video", "3 photos", "2 photos and a video", "Voice message · 0:12" (or the transcript,
 * see `voicePreview`), "📎 Plan.pdf", "3 files" (chat list and banners).
 */
export function mediaSummary(
  media: readonly { kind: "image" | "video" | "audio" | "file"; duration?: number; filename?: string; transcript?: { text: string } }[],
  transcript?: string | null,
): string {
  const voice = media.find((m) => m.kind === "audio");
  if (voice) return voicePreview(voice.duration, voice.transcript?.text || transcript);
  const files = media.filter((m) => m.kind === "file");
  if (files.length === media.length) return files.length === 1 ? `📎 ${files[0].filename ?? t("chats.fileFallback")}` : t("chats.fileCount", { count: files.length });
  const visual = media.filter((m) => m.kind === "image" || m.kind === "video");
  const photos = visual.filter((m) => m.kind === "image").length;
  const videos = visual.length - photos;
  if (!videos) return t("chats.photoCount", { count: photos });
  if (!photos) return t("chats.videoCount", { count: videos });
  if (photos === 1 && videos === 1) return t("chats.photoAndVideo");
  if (videos === 1) return t("chats.photosAndVideo", { count: photos });
  if (photos === 1) return t("chats.photoAndVideos", { count: videos });
  return t("chats.photosAndVideos", { photos, videos });
}

/** The backend for groups: the core for accounts, this browser for the demo. */
export function groups(): GroupBackend {
  return backend().chats?.groups ?? demoGroups;
}
/** Guests can't create groups (accounts only); the demo can. */
export const canCreateGroups = () => backend().canCreateGroups?.() ?? true;
/** A chat with several people: with Guest and Plus guests start small ones too, never communities. */
export const canStartGroups = () => canCreateGroups() || !!planLimits.value.groupMembers;

// ---- the demo: groups kept in this browser ---------------------------------------------------

function stamp(chat: Conversation, event: GroupEvent, authorId = "me") {
  const now = new Date();
  chat.messages.push({
    id: crypto.randomUUID(), authorId, text: "", system: event,
    sentAt: now.toISOString(), time: formatTime(now, { hour: "2-digit", minute: "2-digit" }),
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
    // A group can start with only you (people join later by link).
    if (personIds.length + 1 > GROUP_MEMBER_MAX) throw new Error("409: group_full");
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
    if (chat.personIds.length + fresh.length + 1 > GROUP_MEMBER_MAX) throw new Error("409: group_full");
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
    const days = options.expiresInDays ?? (old ? daysLeft(old) : DEFAULT_EXPIRY_DAYS);
    const link: GroupInviteLink = {
      token: randomToken(), key: randomToken(), version: (old?.version ?? 0) + 1,
      expiresAt: days ? new Date(Date.now() + days * 86_400_000).toISOString() : null,
      maxJoins: options.maxJoins ?? old?.maxJoins ?? null, joins: 0, active: true,
      approval: options.approval ?? old?.approval ?? true,
    };
    if (link.maxJoins === 0) link.maxJoins = null;
    chat.group!.inviteLink = link;
    chat.group!.joinRequests = [];
    saveDemo();
    demoAskToJoin(chat.id);
    return { ...link };
  },
  async updateInviteLink(chatId, options) {
    const chat = demoChat(chatId);
    demoAdmin(chat);
    const link = chat.group!.inviteLink;
    if (!link) throw new Error("404: group_link_unavailable");
    if (options.expiresInDays !== undefined) link.expiresAt = options.expiresInDays ? new Date(Date.now() + options.expiresInDays * 86_400_000).toISOString() : null;
    if (options.maxJoins !== undefined) link.maxJoins = options.maxJoins || null;
    if (options.approval !== undefined) link.approval = options.approval;
    link.active = demoLinkActive(link);
    saveDemo();
    return { ...link };
  },
  async revokeInviteLink(chatId) {
    const chat = demoChat(chatId);
    demoAdmin(chat);
    delete chat.group!.inviteLink;
    chat.group!.joinRequests = [];
    saveDemo();
  },
  async inspectInvite(invite) {
    const own = demo.conversations.find((chat) => chat.group?.inviteLink?.token === invite.token);
    if (own) {
      if (!demoLinkActive(own.group!.inviteLink!)) throw new Error(own.group!.inviteLink!.expiresAt && new Date(own.group!.inviteLink!.expiresAt) <= new Date() ? "410: group_link_expired" : "409: group_link_full");
      const members = own.personIds.length + 1;
      return { chatId: own.id, name: own.title, photo: groupAvatar(own), members, member: true, full: members >= GROUP_MEMBER_MAX, approval: own.group!.inviteLink!.approval, capacity: GROUP_MEMBER_MAX };
    }
    const joined = demo.conversations.find((chat) => chat.id === sampleId(invite));
    // "full" in the token's last letters lets a demo link show a full group (20/20).
    const full = !joined && invite.token.endsWith("FULL");
    const members = full ? GROUP_MEMBER_MAX : (joined?.personIds.length ?? sampleMembers().length) + (joined ? 1 : 0);
    return { chatId: sampleId(invite), name: SAMPLE_GROUP, photo: "", members, member: !!joined, full, approval: true, capacity: GROUP_MEMBER_MAX };
  },
  async joinInvite(invite, onWaiting) {
    const preview = await demoGroups.inspectInvite(invite);
    if (preview.member) return preview.chatId;
    if (preview.full) throw new Error("409: group_full");
    // The sample group approves each person: an admin there accepts after a moment.
    onWaiting?.("approval");
    await new Promise((resolve) => setTimeout(resolve, DEMO_APPROVAL_MS));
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
  async approveJoin(chatId, requestId) {
    const chat = demoChat(chatId);
    demoAdmin(chat);
    const request = chat.group!.joinRequests?.find((entry) => entry.id === requestId);
    if (!request) throw new Error("404: join_request_gone");
    addJoiner(chat, request.personId, request.name);
    chat.group!.joinRequests = chat.group!.joinRequests!.filter((entry) => entry.id !== requestId);
    saveDemo();
  },
  async declineJoin(chatId, requestId) {
    const chat = demoChat(chatId);
    demoAdmin(chat);
    chat.group!.joinRequests = (chat.group!.joinRequests ?? []).filter((entry) => entry.id !== requestId);
    saveDemo();
  },
};

const SAMPLE_GROUP = "Climbing crew"; // i18n-ignore: demo content (a group name people chose)
const DEMO_APPROVAL_MS = 1800;
/** Demo: someone asks to join a group whose link you just made (the demo has no other people
 * with links), so admins see the request with Accept and Decline. */
function demoAskToJoin(chatId: string) {
  setTimeout(() => {
    const chat = demo.conversations.find((entry) => entry.id === chatId);
    const link = chat?.group?.inviteLink;
    if (!chat || !link || !demoLinkActive(link) || chat.personIds.length + 1 >= GROUP_MEMBER_MAX) return;
    // A guest asks first (no account: a name, a placeholder picture and "Guest" on their profile).
    const person = chat.personIds.includes(DEMO_GUEST_ID)
      ? demo.people.find((p) => !isDemoFiller(p) && !chat.personIds.includes(p.id))
      : demoGuest();
    if (!person) return;
    link.joins += 1;
    const request = { id: `request-${crypto.randomUUID()}`, personId: person.id, name: person.name, guest: !!person.guest, approved: false };
    if (link.approval) chat.group!.joinRequests = [...(chat.group!.joinRequests ?? []), request];
    else addJoiner(chat, request.personId, request.name);
    saveDemo();
  }, DEMO_APPROVAL_MS);
}
const DEMO_GUEST_ID = "guest-anna";
/** The demo's guest: someone without an account who joins by link. */
function demoGuest(): Person {
  let guest = demo.people.find((p) => p.id === DEMO_GUEST_ID);
  if (!guest) {
    guest = { id: DEMO_GUEST_ID, name: "Anna", handle: "", location: "", tagline: "", about: "", avatar: "", cover: "", connected: false, following: false, mutual: 0, interests: [], guest: true };
    demo.people.push(guest);
  }
  return guest;
}
function addJoiner(chat: Conversation, personId: string, name: string) {
  if (chat.personIds.length + 1 >= GROUP_MEMBER_MAX) throw new Error("409: group_full");
  chat.personIds = [...chat.personIds, personId];
  stamp(chat, { type: "joined", via: "link", name }, personId);
  // The demo's guest says hello, so there's a message whose name and photo open their profile.
  if (personId === DEMO_GUEST_ID) {
    const now = new Date();
    // i18n-ignore: demo content (a message someone wrote)
    chat.messages.push({ id: crypto.randomUUID(), authorId: personId, text: "Hi all, thanks for having me!", sentAt: now.toISOString(), time: formatTime(now, { hour: "2-digit", minute: "2-digit" }) });
  }
}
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
