/**
 * The real backend (hidden test build only): the shared Rust client core in a Worker.
 * This module is the only code that talks to the worker; it maps core results into the UI's
 * observable `demo` store, so pages render real contacts and posts exactly like fixtures.
 */
import { demo, notify, type ContactDraft } from "../demo";
import { setPhotoLoader } from "../photo-store";
import { placeholderAvatar } from "../contact-cards";
import { observable } from "../store";
import type { Post, PostLocation, SavedContact } from "../types";
import { installBackend } from "./index";
import { API_URL } from "./mode";
import { toCoreForm, toSavedContact } from "./contact-map";
import type { Backend, CoreContact, CorePost, CoreStatus, CoreSyncResult } from "./types";

export const session = observable({
  phase: "starting" as "starting" | "signed_out" | "signed_in" | "locked_elsewhere" | "failed",
  status: null as CoreStatus | null,
  error: "",
  /** WASM download+compile and journal restore times of this page load. */
  timings: null as { wasm_ms: number; restore_ms: number } | null,
  lastSync: "",
  pending: 0,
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
function toPost(p: CorePost): Post | null {
  if (p.body_access === "unreadable" || typeof p.text !== "string") return null;
  const mine = p.author_id === session.status?.account?.id;
  const authorId = mine ? "me" : AUTHOR_PREFIX + p.author_id;
  if (!mine && !demo.people.some((person) => person.id === authorId)) {
    // Authors become people entries so cards can show a name; the People grid ignores them in
    // real mode (it shows only your contacts).
    demo.people.push({ id: authorId, name: p.author, handle: `@${p.author}`, location: "", tagline: "", about: "", avatar: placeholderAvatar(p.author), cover: "", connected: true, following: false, mutual: 0, interests: [] });
  }
  const location: PostLocation | undefined = p.location
    ? { precision: p.location.precision, label: p.location.label, latitude: p.location.lat_e6 / 1e6, longitude: p.location.lon_e6 / 1e6 }
    : undefined;
  return {
    id: p.id,
    authorId,
    text: p.text,
    time: new Date(p.created_at).toLocaleString("en-GB", { day: "numeric", month: "short", hour: "2-digit", minute: "2-digit" }),
    audience: p.visibility === "public" ? "public" : "met",
    liked: !!p.likes?.liked,
    likes: p.likes?.count ?? 0,
    comments: [],
    ...(location ? { location } : {}),
  };
}
export async function refreshFeed() {
  const page = await core<{ posts: CorePost[] }>("feed_page", { limit: 50 });
  demo.posts = page.posts.map(toPost).filter((p): p is Post => !!p);
}

function signedIn(status: CoreStatus) {
  session.status = status;
  session.phase = "signed_in";
  const name = status.account?.username ?? "You";
  demo.me.name = name;
  demo.me.handle = `@${name}`;
  // No profile photo exists for a real account yet: never show the fixture person's picture.
  demo.me.avatar = placeholderAvatar(name);
  void Promise.all([refreshContacts(), refreshFeed().catch(() => {})]).catch((e) => (session.error = String(e.message ?? e)));
  startSyncLoop();
}
/** Signup/login/passkey/pairing finished: the core returns the new status. */
export function adoptStatus(status: CoreStatus) {
  if (status.signed_in) signedIn(status);
}
export async function signOut() {
  stopSyncLoop();
  await core("sign_out");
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
    async publish({ text, audience, location }) {
      const place = location ? { precision: location.precision, label: location.label, lat_e6: Math.round(location.latitude * 1e6), lon_e6: Math.round(location.longitude * 1e6) } : null;
      await core("post", { text, audience, location: place });
      await refreshFeed();
    },
  },
};

/** Start the worker, reopen this device if it has a journal, and install the real backend. */
export async function startRealBackend() {
  installBackend(realBackend);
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
