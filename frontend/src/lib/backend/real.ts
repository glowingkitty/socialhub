/**
 * The real backend (hidden test build only): the shared Rust client core in a Worker.
 * This module is the only code that talks to the worker; it maps core results into the UI's
 * observable `demo` store, so pages render real contacts and posts exactly like fixtures.
 */
import { demo, notify, type ContactDraft } from "../demo";
import { setPhotoLoader } from "../photo-store";
import { placeholderAvatar } from "../contact-cards";
import { observable } from "../store";
import type { Conversation, Post, PostLocation, SavedContact } from "../types";
import { installBackend } from "./index";
import { API_URL } from "./mode";
import { toCoreForm, toSavedContact } from "./contact-map";
import type { Backend, CoreConnection, CoreContact, CorePerson, CorePost, CoreStatus, CoreSyncResult } from "./types";

export const session = observable({
  phase: "starting" as "starting" | "signed_out" | "signed_in" | "locked_elsewhere" | "failed",
  status: null as CoreStatus | null,
  error: "",
  /** WASM download+compile and journal restore times of this page load. */
  timings: null as { wasm_ms: number; restore_ms: number } | null,
  lastSync: "",
  pending: 0,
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

function rememberPerson(person: CorePerson) {
  const id = personId(person.id);
  if (id !== "me" && !demo.people.some((entry) => entry.id === id)) {
    demo.people.push({ id, name: person.username, handle: `@${person.username}`, location: "", tagline: "", about: "", avatar: placeholderAvatar(person.username), cover: "", connected: false, following: false, mutual: 0, interests: [] });
  }
  return id;
}
export async function refreshConnections() {
  const rows = await core<CoreConnection[]>("connections");
  const connections = new Map(rows.map(({ peer, close }) => [rememberPerson(peer), close]));
  for (const person of demo.people) {
    if (!person.id.startsWith(AUTHOR_PREFIX)) continue;
    person.connected = connections.has(person.id);
    person.closeFriend = connections.get(person.id) ?? false;
  }
}
type FeedPage = { posts: CorePost[]; next_cursor: number | null };

function toPost(p: CorePost): Post | null {
  if (p.body_access !== "available" || typeof p.text !== "string") return null;
  const authorId = rememberPerson({ id: p.author_id, username: p.author });
  const location: PostLocation | undefined = p.location
    ? { precision: p.location.precision, label: p.location.label, latitude: p.location.lat_e6 / 1e6, longitude: p.location.lon_e6 / 1e6 }
    : undefined;
  return {
    id: p.id,
    authorId,
    text: p.text,
    time: new Date(p.created_at).toLocaleString("en-GB", { day: "numeric", month: "short", hour: "2-digit", minute: "2-digit" }),
    audience: p.visibility === "public" ? "public" : "met",
    createdAt: p.created_at,
    liked: p.liked ?? false,
    likes: p.likes ?? 0,
    comments: [],
    ...(location ? { location } : {}),
  };
}
let feedRevision = 0;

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
type ChatMessage = { id: string; sender: string; text: string; created_at: string; attachment?: string };
let chatRefresh: Promise<void> | undefined;
const loadedChats = new Set<string>();

function applyChat(chat: ChatRecord) {
  const peers = chat.members.filter((member) => personId(member.id) !== "me");
  const personIds = peers.map(rememberPerson);
  const title = peers.map((member) => member.username).join(", ");
  const existing = demo.conversations.find((entry) => entry.id === chat.id);
  if (existing) {
    existing.personIds = personIds;
    existing.title = title;
    return;
  }
  demo.conversations.push({ id: chat.id, personIds, title, unread: 0, messages: [] });
}

function refreshChats() {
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
    authorId: message.sender === demo.me.name ? "me" : people.get(message.sender) ?? chat.personIds[0],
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
  void Promise.all([refreshContacts(), refreshConnections()]).catch((e) => (session.error = String(e.message ?? e)));
  startSyncLoop();
}
/** Signup/login/passkey/pairing finished: the core returns the new status. */
export function adoptStatus(status: CoreStatus) {
  if (status.signed_in) signedIn(status);
}
export async function signOut() {
  stopSyncLoop();
  ++feedRevision;
  await core("sign_out");
  await chatRefresh?.catch(() => {});
  loadedChats.clear();
  demo.people = demo.people.filter((person) => !person.id.startsWith(AUTHOR_PREFIX));
  demo.conversations = [];
  session.feedCursor = null;
  demo.contacts = [];
  demo.posts = [];
  session.status = null;
  session.phase = "signed_out";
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
export async function passkeyLogin(email: string) {
  const start = await core<Options>("passkey_login_options", { email });
  const credential = (await navigator.credentials.get({ publicKey: PublicKeyCredential.parseRequestOptionsFromJSON(start.options) })) as PublicKeyCredential | null;
  if (!credential) throw new Error("passkey_cancelled");
  adoptStatus(await core<CoreStatus>("passkey_login_finish", { email, challenge_id: start.challenge_id, credential: credentialJson(credential), prf: prfOf(credential) }));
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
  savedWhere: "to your account",
  deletedWhere: "from your account",
  contacts: {
    async save(draft: ContactDraft, id?: string): Promise<SavedContact> {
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
      await core("post", { text, audience: post.audience, parent: post.id });
    },
    async publish({ text, audience, location }) {
      const place = location ? { precision: location.precision, label: location.label, lat_e6: Math.round(location.latitude * 1e6), lon_e6: Math.round(location.longitude * 1e6) } : null;
      await core("post", { text, audience, location: place });
      await refreshFeed();
    },
  },
  setClose: async (id, close) => {
    await core("connection_close", { id: id.slice(AUTHOR_PREFIX.length), close });
    await refreshConnections();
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
export async function startRealBackend() {
  installBackend(realBackend);
  demo.people = demo.people.filter((person) => !person.id.startsWith(AUTHOR_PREFIX));
  demo.conversations = [];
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
    if (started.signed_in) signedIn(started);
    else session.phase = "signed_out";
  } catch (error) {
    session.phase = "failed";
    session.error = String((error as Error).message ?? error);
  }
}
