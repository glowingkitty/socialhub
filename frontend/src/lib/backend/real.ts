/**
 * The real backend (hidden test build only): the shared Rust client core in a Worker.
 * This module is the only code that talks to the worker; it maps core results into the UI's
 * observable `demo` store, so pages render real contacts and posts exactly like fixtures.
 */
import { demo, notify, type ContactDraft } from "../demo";
import { setPhotoLoader } from "../photo-store";
import { placeholderAvatar } from "../contact-cards";
import { observable } from "../store";
import type { Conversation, Post, PostLocation, PostStatus, SavedContact } from "../types";
import { forgetRemoteMedia, registerRemoteMedia } from "../demo-post-store";
import { installBackend } from "./index";
import { API_URL } from "./mode";
import { toCoreForm, toSavedContact } from "./contact-map";
import type { Backend, CoreConnection, CoreContact, CorePerson, CorePost, CoreStatus, CoreSyncResult, ModerationStanding, PostModeration } from "./types";
import { createMediaUploads } from "./post-uploads";
import { discardPostDraft } from "../post-draft-store";
import { localProfile, requireLocalProfile, setLocalUsername, type ProfileReason } from "../local-profile";
import { displayName, social, startSocial, stopSocial, type PendingRequest } from "../social";

export const session = observable({
  phase: "starting" as "starting" | "signed_out" | "guest" | "signed_in" | "locked_elsewhere" | "failed",
  status: null as CoreStatus | null,
  error: "",
  /** WASM download+compile and journal restore times of this page load. */
  timings: null as { wasm_ms: number; restore_ms: number } | null,
  lastSync: "",
  pending: 0,
  peopleSearchAllowed: false,
  feedCursor: null as number | null,
});

let worker: Worker | null = null;
let nextId = 1;
const waiting = new Map<number, { resolve: (v: unknown) => void; reject: (e: Error) => void }>();

/** One core call in the worker. Errors carry the core's error code (`401: …`, `invalid_phone`). */
export function core<T = unknown>(op: string, args: object = {}, bytes?: ArrayBuffer): Promise<T> {
  if (!worker) return Promise.reject(new Error("core_not_started"));
  const id = nextId++;
  return new Promise<T>((resolve, reject) => {
    waiting.set(id, { resolve: resolve as (v: unknown) => void, reject });
    worker!.postMessage({ id, op, args, bytes, apiUrl: API_URL }, bytes ? [bytes] : []);
  });
}

// ---- hydration: core results → the UI store -------------------------------------------------

function applyContacts(list: CoreContact[]) {
  demo.contacts = list.map(toSavedContact).sort((a, b) => (b.addedAt ?? "").localeCompare(a.addedAt ?? ""));
  session.pending = list.filter((c) => c.sync === "pending").length;
}
export async function refreshContacts() {
  applyContacts(await core<CoreContact[]>("contacts"));
}
const AUTHOR_PREFIX = "acct:";
const personId = (id: string) => id === session.status?.account?.id ? "me" : AUTHOR_PREFIX + id;

/** The username the person sent end-to-end encrypted, else their account username. */
const peerName = (person: CorePerson) => displayName(person.id, person.card_name || person.username);

function displayPerson(person: CorePerson) {
  return { id: personId(person.id), name: peerName(person), handle: person.username, location: "",
    tagline: "", about: "", avatar: placeholderAvatar(peerName(person)), cover: "", connected: false,
    following: false, mutual: 0, interests: [] };
}

/**
 * "You've both met" from the core: each connection's peer card carries salted hashes of their
 * connections, matched on this device against ours (only matches come back, no lists).
 */
function applyMutuals(mutuals: Record<string, string[]> | undefined) {
  if (!mutuals) return;
  for (const person of demo.people) {
    if (!person.id.startsWith(AUTHOR_PREFIX)) continue;
    const ids = (mutuals[person.id.slice(AUTHOR_PREFIX.length)] ?? []).map(personId);
    if (JSON.stringify(ids) !== JSON.stringify(person.mutualIds ?? [])) person.mutualIds = ids;
  }
}

function rememberPerson(person: CorePerson) {
  const id = personId(person.id);
  if (id !== "me" && !demo.people.some((entry) => entry.id === id)) {
    demo.people.push({ id, name: peerName(person), handle: person.username ? `@${person.username}` : "", location: "", tagline: "", about: "", avatar: placeholderAvatar(peerName(person)), cover: "", connected: false, following: false, mutual: 0, interests: [] });
  } else if (id !== "me") {
    // A newer end-to-end username replaces the shown name (and the generated avatar).
    const entry = demo.people.find((p) => p.id === id)!;
    const name = peerName(person);
    if (entry.name !== name) {
      entry.name = name;
      entry.avatar = placeholderAvatar(name);
      for (const chat of demo.conversations) if (chat.personIds.length === 1 && chat.personIds[0] === id) chat.title = name;
    }
  }
  return id;
}
export async function refreshConnections() {
  if (session.phase !== "signed_in" && !session.status?.guest_online) return;
  const [rows, { people }] = await Promise.all([
    core<CoreConnection[]>("connections"),
    session.phase === "guest" ? { people: [] } : core<{ people: CorePerson[] }>("following"),
  ]);
  const following = new Set(people.map(rememberPerson));
  const connections = new Map(rows.map(({ peer, close }) => [rememberPerson(peer), close]));
  for (const person of demo.people) {
    if (!person.id.startsWith(AUTHOR_PREFIX)) continue;
    person.following = following.has(person.id);
    person.connected = connections.has(person.id);
    person.closeFriend = connections.get(person.id) ?? false;
  }
}
type FeedPage = { posts: CorePost[]; next_cursor: number | null };

const STATUSES = new Set(["published", "pending_moderation", "held", "blocked", "restricted", "removed"]);
function toPost(p: CorePost): Post | null {
  if (p.body_access !== "available" || typeof p.text !== "string") return null;
  if (p.media?.length) registerRemoteMedia(p.id, p.media, (index, part) => core<ArrayBuffer>("post_media", { post: p.id, index, part }));
  const status = p.status && STATUSES.has(p.status) && p.status !== "published" ? p.status as PostStatus : undefined;
  const authorId = rememberPerson({ id: p.author_id, username: p.author });
  const location: PostLocation | undefined = p.location
    ? { precision: p.location.precision, label: p.location.label, latitude: p.location.lat_e6 / 1e6, longitude: p.location.lon_e6 / 1e6 }
    : undefined;
  // AI labels name media item indexes; the UI counts attachments by position.
  const aiIndexes = new Set((p.labels ?? []).filter((label) => label?.ai).map((label) => label.index));
  const aiMedia = p.media?.length
    ? p.media.flatMap((item, position) => aiIndexes.has(item.index) ? [position] : [])
    : [...aiIndexes].sort((a, b) => a - b);
  return {
    id: p.id,
    authorId,
    text: p.text,
    time: new Date(p.created_at).toLocaleString("en-GB", { day: "numeric", month: "short", hour: "2-digit", minute: "2-digit" }),
    audience: p.visibility === "public" ? "public" : p.audience_kind ?? "met",
    createdAt: p.created_at,
    liked: p.liked ?? false,
    likes: p.likes ?? 0,
    comments: [],
    ...(location ? { location } : {}),
    ...(aiMedia.length ? { ai: true, aiMedia } : {}),
    ...(status ? { status, moderationReason: p.moderation?.reason || undefined } : {}),
  };
}
let feedRevision = 0;

/** Composer attachments upload in the background while the post is still being written. */
const uploads = createMediaUploads(core, () => session.phase === "signed_in");

export async function refreshFeed() {
  const revision = ++feedRevision;
  const page = await core<FeedPage>("feed_page", { limit: 30 });
  if (revision !== feedRevision) return;
  const existing = new Map(demo.posts.map((post) => [post.id, post]));
  demo.posts = page.posts.map(toPost).filter((p): p is Post => !!p);
  for (const post of demo.posts) post.comments = existing.get(post.id)?.comments ?? [];
  session.feedCursor = page.next_cursor;
}

type ChatRecord = { id: string; members: CorePerson[] };
type ChatMessage = { id: string; sender: string; sender_id?: string; text: string; created_at: string; attachment?: string };
let chatRefresh: Promise<void> | undefined;
const loadedChats = new Set<string>();

function applyChat(chat: ChatRecord) {
  const peers = chat.members.filter((member) => personId(member.id) !== "me");
  const personIds = peers.map(rememberPerson);
  const title = peers.map(peerName).join(", ");
  const existing = demo.conversations.find((entry) => entry.id === chat.id);
  if (existing) {
    existing.personIds = personIds;
    existing.title = title;
    return;
  }
  demo.conversations.push({ id: chat.id, personIds, title, unread: 0, messages: [] });
}

function refreshChats() {
  if (session.phase !== "signed_in" && !session.status?.guest_online) return Promise.resolve();
  chatRefresh ??= (async () => {
    const { chats } = await core<{ chats: { id: string }[] }>("chats");
    const existing = new Set(demo.conversations.map((chat) => chat.id));
    const active = new Set(chats.map(({ id }) => id));
    for (const { id } of chats) {
      if (!existing.has(id)) applyChat(await core<ChatRecord>("chat_info", { id }));
    }
    demo.conversations = demo.conversations.filter((chat) => active.has(chat.id));
  })().finally(() => { chatRefresh = undefined; });
  return chatRefresh;
}

async function readChat(id: string) {
  const chat = demo.conversations.find((entry) => entry.id === id);
  if (!chat) return;
  const list = await core<ChatMessage[]>("chat_messages", { id, archive: !loadedChats.has(id) });
  const people = new Map(demo.people.map(({ name, id }) => [name, id]));
  const messages: Conversation["messages"] = list.map((message) => ({
    id: message.id,
    authorId: message.sender_id ? personId(message.sender_id) : message.sender === demo.me.name ? "me" : people.get(message.sender) ?? chat.personIds[0],
    text: message.text,
    time: new Date(message.created_at).toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" }),
    ...(message.attachment ? { attachment: message.attachment } : {}),
  }));
  if (messages.length !== chat.messages.length || messages.some((message, index) => chat.messages[index]?.id !== message.id)) {
    chat.messages = messages;
  }
  loadedChats.add(id);
}

function signedIn(status: CoreStatus) {
  session.status = status;
  session.phase = "signed_in";
  session.peopleSearchAllowed = false;
  void core<{ plan: string; profile_status: string }>("me").then((account) => {
    if (session.phase === "signed_in" && session.status?.account?.id === status.account?.id) {
      session.peopleSearchAllowed = account.plan !== "free" && account.profile_status === "validated";
    }
  }).catch(() => {});
  const name = status.account?.username ?? "You";
  demo.me.name = name;
  demo.me.handle = `@${name}`;
  // No profile photo exists for a real account yet: never show the fixture person's picture.
  demo.me.avatar = placeholderAvatar(name);
  demo.me.location = "";
  demo.me.currentCity = null;
  demo.me.homeCity = "";
  demo.me.country = "";
  demo.me.about = "";
  demo.me.tagline = "";
  demo.me.cover = "";
  demo.me.interests = [];
  delete demo.me.homeAddress;
  if (status.account?.username) setLocalUsername(status.account.username);
  void Promise.all([refreshContacts(), refreshConnections()]).catch((e) => (session.error = String(e.message ?? e)));
  startSyncLoop();
  startSocial(socialSource);
}

/** Without an account the own profile shows the local username and no photo. */
export function applyGuestMe() {
  if (session.phase === "signed_in") return;
  const name = localProfile.username;
  demo.me.name = name || "Your profile";
  demo.me.handle = name ? `@${name}` : "";
  demo.me.avatar = "";
  // No "connected" tick on your own guest portrait (that flag belongs to the fixture person).
  demo.me.connected = false;
  demo.me.location = "";
  demo.me.currentCity = null;
  demo.me.homeCity = "";
  demo.me.country = "";
  demo.me.about = "";
  demo.me.tagline = "";
  demo.me.cover = "";
  demo.me.interests = [];
  delete demo.me.homeAddress;
}
/** Signup/login/passkey/pairing finished: the core returns the new status. */
export function adoptStatus(status: CoreStatus) {
  if (!status.signed_in) return;
  if (status.anonymous) {
    session.status = status;
    session.phase = "guest";
    applyGuestMe();
    if (status.guest_online) startSocial(socialSource);
  } else signedIn(status);
}

/**
 * The guest's device identity exists only after the username and consent sheet: create it
 * now (or store a newly chosen username in an identity from before the sheet existed).
 */
export async function ensureGuestIdentity(reason: ProfileReason) {
  await startRealBackend();
  if (session.phase === "signed_in") return;
  await requireLocalProfile(reason);
  if (session.phase === "signed_out") adoptStatus(await core<CoreStatus>("guest_start", { username: localProfile.username }));
  else await syncProfileName();
  applyGuestMe();
}
/** Keep the core's profile (sent end-to-end to connections) in step with the local one. */
export async function syncProfileName() {
  if (session.phase !== "guest" || !localProfile.username) return;
  const current = await core<{ username: string | null }>("profile").catch(() => ({ username: null }));
  if (current.username !== localProfile.username) await core("profile_set", { username: localProfile.username });
}
export async function connectDevice(reason: ProfileReason = "connect") {
  await ensureGuestIdentity(reason);
  if (session.phase === "signed_in") return;
  if (session.phase !== "guest") throw new Error("This browser’s local storage is unavailable.");
  if (!session.status?.guest_online) adoptStatus(await core<CoreStatus>("guest_connect"));
}

// ---- live connection state (requests, E2E usernames, chat activity) ----------------------

type CoreRequest = { id: string; sender?: CorePerson; peer?: CorePerson; name?: string | null; direction?: "incoming" | "outgoing" };
const socialSource = {
  async requests() {
    const rows = await core<CoreRequest[]>("connection_requests");
    const map = (row: CoreRequest): PendingRequest => {
      const person = row.sender ?? row.peer!;
      const name = row.name || peerName(person);
      return { id: row.id, personId: personId(person.id), name, avatar: placeholderAvatar(name) };
    };
    return {
      incoming: rows.filter((row) => (row.direction ?? "incoming") === "incoming").map(map),
      outgoing: rows.filter((row) => row.direction === "outgoing").map(map),
    };
  },
  async names() {
    const { names, mutuals } = await core<{ names: Record<string, string>; mutuals?: Record<string, string[]> }>("peer_cards_sync");
    applyMutuals(mutuals);
    const before = JSON.stringify(social.names);
    if (JSON.stringify(names) !== before) {
      social.names = names;
      await refreshConnections();
    }
    return names;
  },
  async chats() {
    if (!demo.conversations.length) await refreshChats();
    const { chats } = await core<{ chats: { id: string; sequence?: number }[] }>("chats");
    if (chats.some(({ id }) => !demo.conversations.some((chat) => chat.id === id))) await refreshChats();
    return chats.map(({ id, sequence }) => ({ id, sequence: sequence ?? 0 }));
  },
  async latest(chatId: string) {
    await readChat(chatId);
    const chat = demo.conversations.find((entry) => entry.id === chatId);
    const message = chat?.messages.at(-1);
    if (!chat || !message) return null;
    const sender = demo.people.find((person) => person.id === message.authorId);
    return { sender: sender?.name ?? chat.title, text: message.attachment ? `Sent ${message.attachment}` : message.text, own: message.authorId === "me", avatar: sender?.avatar };
  },
  connected: (id: string) => !!demo.people.find((person) => person.id === id)?.connected,
};

export async function signOut() {
  // An unfinished post belongs to this account: drop its uploads and the stored draft.
  uploads.discardAll();
  await discardPostDraft().catch(() => {});
  stopSyncLoop();
  stopSocial();
  ++feedRevision;
  await core("sign_out");
  await chatRefresh?.catch(() => {});
  loadedChats.clear();
  demo.people = demo.people.filter((person) => !person.id.startsWith(AUTHOR_PREFIX));
  demo.conversations = [];
  demo.events = [];
  demo.spaces = [];
  session.feedCursor = null;
  demo.contacts = [];
  demo.posts = [];
  forgetRemoteMedia();
  session.peopleSearchAllowed = false;
  session.status = null;
  session.phase = "signed_out";
  applyGuestMe();
}

// ---- background sync --------------------------------------------------------------------

let timer: ReturnType<typeof setInterval> | undefined;
let syncing = false;
/** Pull/merge/push contacts; refresh the list only when something changed. */
export async function syncNow() {
  if (syncing || session.phase !== "signed_in") return;
  syncing = true;
  try {
    const r = await core<CoreSyncResult>("contacts_sync");
    session.lastSync = new Date().toISOString();
    if (r.pulled || r.pushed || r.pending !== session.pending) await refreshContacts();
  } catch (error) {
    session.error = String((error as Error).message ?? error);
  } finally {
    syncing = false;
  }
}
const SYNC_MS = Number(import.meta.env.VITE_SOCIALHUB_SYNC_MS) || 4000;
function startSyncLoop() {
  stopSyncLoop();
  timer = setInterval(() => {
    if (document.visibilityState === "visible") void syncNow();
  }, SYNC_MS);
  window.addEventListener("focus", onFocus);
}
function stopSyncLoop() {
  if (timer) clearInterval(timer);
  timer = undefined;
  window.removeEventListener("focus", onFocus);
}
const onFocus = () => void syncNow();

// ---- passkeys (WebAuthn runs here; the core does every key operation) ----------------------

const toB64 = (buffer: ArrayBuffer) => {
  let s = "";
  for (const b of new Uint8Array(buffer)) s += String.fromCharCode(b);
  return btoa(s);
};
/**
 * The credential as the server reads it. `clientExtensionResults` is left out on purpose:
 * with PRF it can contain the PRF output, which must never leave this device.
 */
function credentialJson(credential: PublicKeyCredential) {
  const { id, rawId, type, response, authenticatorAttachment } = credential.toJSON();
  return { id, rawId, type, response, authenticatorAttachment };
}
function prfOf(credential: PublicKeyCredential) {
  const first = credential.getClientExtensionResults().prf?.results?.first;
  if (!first) throw new Error("passkey_prf_unavailable");
  return toB64(first instanceof ArrayBuffer ? first : (first as ArrayBufferView).buffer as ArrayBuffer);
}
type Options = { challenge_id: string; options: PublicKeyCredentialRequestOptionsJSON };
export async function passkeyLogin() {
  const discovery = await core<Options>("passkey_login_options");
  const chosen = await navigator.credentials.get({
    publicKey: PublicKeyCredential.parseRequestOptionsFromJSON(discovery.options),
  }) as PublicKeyCredential | null;
  if (!chosen) throw new Error("passkey_cancelled");
  const start = await core<Options>("passkey_login_discover", { challenge_id: discovery.challenge_id, credential: credentialJson(chosen) });
  const credential = (await navigator.credentials.get({ publicKey: PublicKeyCredential.parseRequestOptionsFromJSON(start.options) })) as PublicKeyCredential | null;
  if (!credential) throw new Error("passkey_cancelled");
  adoptStatus(await core<CoreStatus>("passkey_login_finish", { challenge_id: start.challenge_id, credential: credentialJson(credential), prf: prfOf(credential) }));
}
export async function enrollPasskey() {
  const start = await core<{ challenge_id: string; options: PublicKeyCredentialCreationOptionsJSON }>("passkey_register_options");
  const created = (await navigator.credentials.create({ publicKey: PublicKeyCredential.parseCreationOptionsFromJSON(start.options) })) as PublicKeyCredential | null;
  if (!created) throw new Error("passkey_cancelled");
  const registered = await core<{ credential_id: string; next: Options }>("passkey_register_finish", { challenge_id: start.challenge_id, credential: credentialJson(created) });
  const assertion = (await navigator.credentials.get({ publicKey: PublicKeyCredential.parseRequestOptionsFromJSON(registered.next.options) })) as PublicKeyCredential | null;
  if (!assertion) throw new Error("passkey_cancelled");
  await core("passkey_enroll", { challenge_id: registered.next.challenge_id, credential_id: registered.credential_id, credential: credentialJson(assertion), prf: prfOf(assertion) });
}

// ---- pairing links ----------------------------------------------------------------------

/** A `#purpose=device-pair&pair_id=…&receiving_public_key=…` link (QR or pasted), or null. */
export function parsePairLink(text: string): { pair_id: string; receiving_public_key: string } | null {
  const hash = text.includes("#") ? text.slice(text.indexOf("#") + 1) : text;
  const p = new URLSearchParams(hash);
  const pair_id = p.get("pair_id"), receiving_public_key = p.get("receiving_public_key");
  return p.get("purpose") === "device-pair" && pair_id && receiving_public_key ? { pair_id, receiving_public_key } : null;
}

// ---- the Backend the UI calls -------------------------------------------------------------

const realBackend: Backend = {
  mode: "real",
  get savedWhere() { return session.phase === "signed_in" ? "to your account" : "in this browser"; },
  get deletedWhere() { return session.phase === "signed_in" ? "from your account" : "from this browser"; },
  contacts: {
    async save(draft: ContactDraft, id?: string): Promise<SavedContact> {
      await ensureGuestIdentity("contact");
      const existing = id ? demo.contacts.find((c) => c.id === id) : undefined;
      const bytes = draft.photo ? await draft.photo.arrayBuffer() : undefined;
      const removePhoto = !!existing?.photoId && !draft.photoId && !draft.photo;
      const saved = await core<CoreContact>("contact_save", { id, form: toCoreForm(draft, existing), remove_photo: removePhoto }, bytes);
      await refreshContacts();
      void syncNow();
      return demo.contacts.find((c) => c.id === saved.id) ?? toSavedContact(saved);
    },
    async remove(id: string) {
      await core("contact_delete", { id });
      demo.contacts = demo.contacts.filter((c) => c.id !== id);
      void syncNow();
    },
  },
  posts: {
    async refresh() { await refreshConnections(); await refreshFeed(); },
    hasOlder: () => session.feedCursor !== null,
    async loadOlder() {
      const before = session.feedCursor;
      if (before === null) return;
      const revision = feedRevision;
      const page = await core<FeedPage>("feed_page", { before, limit: 30 });
      if (revision !== feedRevision || before !== session.feedCursor) return;
      const existing = new Set(demo.posts.map((post) => post.id));
      demo.posts.push(...page.posts.map(toPost).filter((post): post is Post => !!post && !existing.has(post.id)));
      session.feedCursor = page.next_cursor;
    },
    async like(post) {
      const like = !post.liked;
      await core("post_like", { id: post.id, like });
      post.likes += like ? 1 : -1;
      post.liked = like;
    },
    async replies(post) {
      const page = await core<FeedPage>("post_replies", { id: post.id });
      return page.posts.filter((entry) => entry.body_access === "available" && typeof entry.text === "string")
        .reverse().map(({ id, author, text }) => ({ id, author, text: text! }));
    },
    async reply(post, text) {
      await core("post", { text, audience: post.audience === "public" ? "public" : "met", parent: post.id });
    },
    uploads,
    async moderation() {
      if (session.phase !== "signed_in") return null;
      return core<ModerationStanding>("moderation_status");
    },
    async publish({ text, audience, location, media }, progress) {
      const place = location ? { precision: location.precision, label: location.label, lat_e6: Math.round(location.latitude * 1e6), lon_e6: Math.round(location.longitude * 1e6) } : null;
      const items = media ?? [];
      // Usually uploaded already while the post was written; otherwise this starts or resumes them.
      // On an error the uploads stay, so trying again doesn't send them again.
      const handles = await uploads.ready(items, progress);
      progress?.(audience === "public" ? { stage: "checking" } : { stage: "sending" });
      const result = await core<{ id: string; status?: string; moderation?: PostModeration }>("post", { text, audience, location: place, media: handles });
      // `post` used the handles, whatever the outcome.
      uploads.consumed(items.map(({ id }) => id));
      const status = (result.status as PostStatus | undefined) ?? "published";
      if (status === "blocked") {
        // Not stored as a post: the draft stays in the composer, so upload its media again.
        for (const item of items) uploads.add(item);
      } else await refreshFeed();
      return { id: result.id, status, reason: result.moderation?.reason, moderation: result.moderation };
    },
    async remove(post) {
      await core("post_delete", { id: post.id });
      forgetRemoteMedia(post.id);
      demo.posts = demo.posts.filter((entry) => entry.id !== post.id);
    },
    async report({ kind, id, reason, note, text, chatId }) {
      const target = kind === "profile" && id.startsWith(AUTHOR_PREFIX) ? id.slice(AUTHOR_PREFIX.length) : id;
      const result = await core<{ restricted?: boolean }>("report", { kind, id: target, reason, note: note ?? "", text, chat_id: chatId });
      if (kind === "post") demo.posts = demo.posts.filter((entry) => entry.id !== id);
      return { restricted: !!result.restricted };
    },
    async authorPosts(personId) {
      const author = personId === "me" ? session.status?.account?.id : personId.startsWith(AUTHOR_PREFIX) ? personId.slice(AUTHOR_PREFIX.length) : undefined;
      if (!author) return [];
      const page = await core<FeedPage>("author_page", { id: author, limit: 50 });
      return page.posts.map(toPost).filter((post): post is Post => !!post);
    },
  },
  events: {
    async refresh() {
      const { events } = await core<{ events: {
        id: string; title: string; description: string; starts_at: string; ends_at: string; external_url: string | null; going: boolean;
      }[] }>("events");
      demo.events = events.map((event) => ({
        id: event.id, title: event.title, description: event.description, startsAt: event.starts_at,
        date: new Date(event.starts_at).toLocaleDateString([], { weekday: "short", month: "short", day: "numeric" }),
        time: `${new Date(event.starts_at).toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" })} – ${new Date(event.ends_at).toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" })}`,
        externalUrl: event.external_url ?? undefined, going: event.going,
        venue: "", spaceId: "", image: "", category: "", attendees: [], address: "", x: 0, y: 0,
      }));
    },
    async create(event) {
      await core("event_create", event);
      await realBackend.events!.refresh();
    },
    async join(id) {
      await core("event_join", { id });
      await realBackend.events!.refresh();
    },
  },
  spaces: {
    async refresh() {
      const { spaces } = await core<{ spaces: {
        id: string; title: string; category: string; description: string; address: string | null;
        hours: string | null; city: string | null; latitude: number | null; longitude: number | null; saved: boolean; saves: number;
      }[] }>("spaces");
      demo.spaces = spaces.map((space) => ({
        id: space.id, title: space.title, category: space.category, description: space.description, saved: space.saved,
        address: space.address ?? "", hours: space.hours ?? "", city: space.city ?? undefined,
        latitude: space.latitude ?? undefined, longitude: space.longitude ?? undefined,
        distance: space.city ?? "", rating: `${space.saves} saved`, image: "", visitors: [], x: 0, y: 0,
      }));
    },
    async create(space) {
      await core("space_create", space);
      await realBackend.spaces!.refresh();
    },
    async save(id, saved) {
      await core("space_save", { id, saved });
      await realBackend.spaces!.refresh();
    },
  },
  refreshPeople: refreshConnections,
  follow: async (id, following) => {
    await core("follow", { id: id.slice(AUTHOR_PREFIX.length), following });
    await refreshConnections();
  },
  disconnect: async (id) => {
    await core("disconnect", { id: id.slice(AUTHOR_PREFIX.length) });
    await refreshConnections();
    await refreshFeed();
  },
  requestConnection: async (id) => {
    await core("connection_request", { id: id.slice(AUTHOR_PREFIX.length) });
  },
  setClose: async (id, close) => {
    await core("connection_close", { id: id.slice(AUTHOR_PREFIX.length), close });
    await refreshConnections();
  },
  ensureIdentity: ensureGuestIdentity,
  async renameProfile(username) {
    setLocalUsername(username);
    applyGuestMe();
    await syncProfileName();
  },
  canAttachFiles: () => session.phase === "signed_in",
  checkUsername: (name) => core<{ valid: boolean; available: boolean; suggestions: string[] }>("username_check", { username: name }),
  canSearchPeople: () => session.phase === "signed_in" && session.peopleSearchAllowed,
  async searchPeople(query) {
    if (!realBackend.canSearchPeople?.()) return [];
    const { people } = await core<{ people: CorePerson[] }>("people", { query });
    return people.filter((person) => personId(person.id) !== "me").map(displayPerson);
  },
  connectionCodes: {
    async create() {
      await connectDevice("share");
      return core<{ token: string; refresh_in_ms: number }>("connection_code");
    },
    async scan(token) {
      await connectDevice("connect");
      const { peer, state } = await core<{ peer: CorePerson; state: string }>("connection_scan", { token });
      return { id: personId(peer.id), name: peerName(peer), pending: state === "pending" };
    },
    async requests() {
      if (session.phase !== "signed_in" && !session.status?.guest_online) return [];
      await refreshConnections();
      return (await socialSource.requests()).incoming.map(({ id, name }) => ({ id, name }));
    },
    async accept(id) {
      await core("connection_accept", { id });
      social.incoming = social.incoming.filter((request) => request.id !== id);
      await socialSource.names().catch(() => {});
      await refreshConnections();
    },
    async decline(id) {
      await core("connection_decline", { id });
      social.incoming = social.incoming.filter((request) => request.id !== id);
    },
  },
  chats: {
    refresh: refreshChats,
    async create(id) {
      const existing = demo.conversations.find((chat) => chat.personIds.length === 1 && chat.personIds[0] === id);
      if (existing) return existing.id;
      const { id: chatId } = await core<{ id: string }>("chat_create", { peer_id: id.slice(AUTHOR_PREFIX.length) });
      applyChat(await core<ChatRecord>("chat_info", { id: chatId }));
      return chatId;
    },
    read: readChat,
    async send(id, text, file) {
      // Files are for accounts only (the server refuses guest uploads as well).
      if (file && session.phase !== "signed_in") throw new Error("account_required");
      if (file && file.size > 4 * 1024 * 1024) throw new Error("The attachment is larger than 4 MiB.");
      await core("chat_send", { id, text, filename: file?.name }, await file?.arrayBuffer());
    },
    async download(chat, message, name) {
      const bytes = await core<ArrayBuffer>("chat_file", { chat, message });
      const href = URL.createObjectURL(new Blob([bytes], { type: "application/octet-stream" }));
      const link = document.createElement("a");
      link.href = href;
      link.download = name;
      link.click();
      setTimeout(() => URL.revokeObjectURL(href), 1000);
    },
  },
};

/** Start the worker, reopen this device if it has a journal, and install the real backend. */
let startup: Promise<void> | undefined;
export function startRealBackend() {
  return startup ??= initializeRealBackend();
}

async function initializeRealBackend() {
  installBackend(realBackend);
  demo.people = demo.people.filter((person) => !person.id.startsWith(AUTHOR_PREFIX));
  demo.conversations = [];
  demo.events = [];
  demo.spaces = [];
  demo.contacts = [];
  demo.posts = [];
  setPhotoLoader(async (photoId) => {
    const contactId = photoId.split(":")[1];
    const buffer = await core<ArrayBuffer>("photo", { id: contactId });
    return new Blob([buffer]);
  });
  worker = new Worker(new URL("./core.worker.ts", import.meta.url), { type: "module", name: "socialhub-core" });
  worker.onmessage = (event: MessageEvent<{ id: number; ok: boolean; result?: unknown; error?: string }>) => {
    const w = waiting.get(event.data.id);
    if (!w) return;
    waiting.delete(event.data.id);
    if (event.data.ok) w.resolve(event.data.result);
    else w.reject(new Error(event.data.error));
  };
  worker.onerror = (event) => {
    session.phase = "failed";
    session.error = event.message || "core_worker_failed";
  };
  try {
    const started = await core<CoreStatus & { locked_elsewhere?: boolean; restore_error?: string; timings?: { wasm_ms: number; restore_ms: number } }>("start");
    if (started.locked_elsewhere) {
      session.phase = "locked_elsewhere";
      return;
    }
    session.timings = started.timings ?? null;
    console.info("[socialhub-core] wasm", started.timings);
    if (started.restore_error) notify("This device's saved session couldn't be opened. Please log in again.");
    if (started.signed_in) {
      adoptStatus(started);
      if (started.anonymous) {
        await refreshContacts();
        void Promise.all([refreshConnections(), refreshChats()]).catch((error: Error) => notify(error.message));
      }
    }
    else {
      session.phase = "signed_out";
      applyGuestMe();
    }
  } catch (error) {
    session.phase = "failed";
    session.error = String((error as Error).message ?? error);
  }
}
