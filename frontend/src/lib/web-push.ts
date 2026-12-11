/**
 * Browser notifications for chat reminders (docs/specs/chat-reminders.md): permission, the
 * reminder service worker, the Web Push subscription and the encrypted snapshot the worker
 * words notifications from.
 *
 * - Permission is asked only in context: when you set your first reminder, turn reply
 *   reminders on, tap "Allow notifications" in settings, or answer the in-context card after
 *   a first message, post or event (docs/specs/notification-permission.md). Never on page load.
 * - No progressive web app: no manifest or install prompt. Desktop Chrome, Edge, Firefox and
 *   Safari deliver push to an ordinary website with a service worker. iOS/iPadOS Safari only
 *   does so for home-screen web apps, so there reminders show while SocialHub is open
 *   (the Apple app covers iPhone and iPad).
 * - Only signed-up accounts subscribe (the server needs to know where to send the wake-up).
 *   Guests and the demo get reminders while the page is open.
 * - The snapshot holds chat names and which reminder id belongs to which chat, encrypted with a
 *   non-extractable AES-GCM key kept in this origin's IndexedDB (like the core's master key
 *   wrap), so it is not readable as plain text on disk. It is deleted on sign-out.
 * - The snapshot also carries the notification texts in the UI language (`workerTexts`), so the
 *   worker words notifications in it; the worker keeps the English texts as its fallback.
 */
import { language, subscribeLanguage, t, type MessageKey } from "#lib/i18n";
import { observable } from "./store";

const SW_URL = "/reminder-sw.js";
const DB = "socialhub-reminders";
const STORE = "kv";
const AAD = new TextEncoder().encode("socialhub-reminder-snapshot-v1");
const SUBSCRIPTION_KEY = "socialhub-push-subscription-v1";

export type PushSupport = "push" | "ios" | "none";
export interface PushApi {
  pushKey(): Promise<string>;
  subscribe(id: string, subscription: { endpoint: string; p256dh: string; auth: string }): Promise<void>;
  unsubscribe(id: string): Promise<void>;
  /**
   * Content notifications (docs/specs/push-notifications.md): this browser's notification public
   * key (b64url, raw 32 bytes), so other devices seal previews to it (core op
   * `notification_key_register`).
   */
  notificationKey?(publicKey: string): Promise<void>;
}

export const pushState = observable({
  permission: (typeof Notification === "undefined" ? "unsupported" : Notification.permission) as NotificationPermission | "unsupported",
  /** This browser is subscribed for this account (reminders arrive while SocialHub is closed). */
  subscribed: false,
});

const isIos = () =>
  typeof navigator !== "undefined" &&
  (/iPad|iPhone|iPod/.test(navigator.userAgent) || (navigator.platform === "MacIntel" && navigator.maxTouchPoints > 1));

/** What this browser can do while SocialHub is closed. */
export function pushSupport(): PushSupport {
  if (typeof window === "undefined") return "none";
  const ok = "serviceWorker" in navigator && "PushManager" in window && typeof Notification !== "undefined";
  if (ok) return "push";
  return isIos() ? "ios" : "none";
}

export function refreshPermission() {
  pushState.permission = typeof Notification === "undefined" ? "unsupported" : Notification.permission;
}

/** Asks for notification permission (in context only). Resolves to whether it is granted. */
export async function askPermission(): Promise<boolean> {
  if (typeof Notification === "undefined") return false;
  if (Notification.permission === "default") {
    try {
      await Notification.requestPermission();
    } catch {
      /* Treated as not granted. */
    }
  }
  refreshPermission();
  return Notification.permission === "granted";
}

async function registration() {
  if (pushSupport() !== "push") return null;
  try {
    return await navigator.serviceWorker.register(SW_URL, { scope: "/" });
  } catch {
    return null;
  }
}

const b64url = (buffer: ArrayBuffer | null) => {
  if (!buffer) return "";
  let s = "";
  for (const b of new Uint8Array(buffer)) s += String.fromCharCode(b);
  return btoa(s).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
};
const fromB64url = (text: string) => Uint8Array.from(atob(text.replace(/-/g, "+").replace(/_/g, "/")), (c) => c.charCodeAt(0));

/**
 * With permission granted: registers the worker and, for an account, makes sure this browser's
 * push subscription is on the server. Never asks for permission itself.
 */
export async function ensurePush(api: PushApi | null) {
  refreshPermission();
  if (pushState.permission !== "granted") {
    pushState.subscribed = false;
    return false;
  }
  const reg = await registration();
  if (!reg || !api) {
    pushState.subscribed = false;
    return false;
  }
  try {
    const key = await api.pushKey();
    let subscription = await reg.pushManager.getSubscription();
    const current = subscription?.options.applicationServerKey;
    if (subscription && current && b64url(current) !== key) {
      await subscription.unsubscribe();
      subscription = null;
    }
    subscription ??= await reg.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: fromB64url(key) });
    let id = "";
    try {
      id = localStorage.getItem(SUBSCRIPTION_KEY) || "";
    } catch {
      /* A new id each time is fine. */
    }
    if (!id) {
      id = crypto.randomUUID();
      try {
        localStorage.setItem(SUBSCRIPTION_KEY, id);
      } catch {
        /* Same as above. */
      }
    }
    await api.subscribe(id, {
      endpoint: subscription.endpoint,
      p256dh: b64url(subscription.getKey("p256dh")),
      auth: b64url(subscription.getKey("auth")),
    });
    pushState.subscribed = true;
    if (api.notificationKey) {
      const publicKey = await notificationKey().catch(() => null);
      if (publicKey && registeredKey !== publicKey) {
        await api.notificationKey(publicKey).then(() => { registeredKey = publicKey; }).catch(() => {});
      }
    }
    return true;
  } catch {
    pushState.subscribed = false;
    return false;
  }
}

/** This browser's push endpoint, if it is subscribed (marks "This browser" in a push test). */
export async function currentEndpoint(): Promise<string | undefined> {
  if (pushSupport() !== "push") return undefined;
  const reg = await navigator.serviceWorker.getRegistration("/").catch(() => undefined);
  return (await reg?.pushManager.getSubscription().catch(() => null))?.endpoint ?? undefined;
}

/** Sign-out: this browser stops getting the account's reminders and forgets the snapshot. */
export async function dropPush(api: PushApi | null) {
  pushState.subscribed = false;
  let id = "";
  try {
    id = localStorage.getItem(SUBSCRIPTION_KEY) || "";
    localStorage.removeItem(SUBSCRIPTION_KEY);
  } catch {
    /* Nothing stored. */
  }
  if (id && api) await api.unsubscribe(id).catch(() => {});
  if (pushSupport() === "push") {
    const reg = await navigator.serviceWorker.getRegistration("/").catch(() => undefined);
    await (await reg?.pushManager.getSubscription().catch(() => null))?.unsubscribe().catch(() => false);
  }
  await clearSnapshot();
  await clearNotificationKey();
}

function idb<T>(mode: IDBTransactionMode, run: (store: IDBObjectStore) => IDBRequest | void): Promise<T | undefined> {
  return new Promise((resolve, reject) => {
    const open = indexedDB.open(DB, 1);
    open.onupgradeneeded = () => open.result.createObjectStore(STORE);
    open.onerror = () => reject(open.error);
    open.onsuccess = () => {
      const tx = open.result.transaction(STORE, mode);
      const request = run(tx.objectStore(STORE));
      tx.oncomplete = () => {
        open.result.close();
        resolve(request ? (request.result as T) : undefined);
      };
      tx.onerror = () => reject(tx.error);
    };
  });
}

export interface ReminderSnapshot {
  chats: Record<string, { title: string }>;
  /** Manual reminder id → chat id. */
  wakes: Record<string, string>;
  /** The worker's notification texts in the UI language (`workerTexts`). */
  texts?: WorkerTexts;
}

/**
 * Texts the service worker (static/reminder-sw.js, static/notification-seal.js) words its
 * notifications with: `{name}`-style placeholders; a plural message is one template per CLDR
 * category with `{count}` for the number. `$lang` picks the worker's plural rules.
 */
export type WorkerTexts = { $lang: string } & Record<string, string | Record<string, string>>;
const WORKER_PLAIN: MessageKey[] = [
  "notifications.replyTitle", "notifications.replyUnknownOne", "notifications.manualTitleUnnamed", "notifications.manualBody",
  "notifications.manualBodyUnnamed", "notifications.callAnswer", "notifications.callDecline", "notifications.newMessage",
  "notifications.callJoin", "notifications.missedGroupCall", "notifications.missedGroupCallIn",
  "notifications.callingGroup", "notifications.callingGroupOnly", "notifications.incomingGroupCall",
  "notifications.groupCallBody", "notifications.callMediaVoice", "notifications.callMediaVideo",
  "notifications.newMessageGroup", "notifications.groupFallback", "notifications.likeGeneric", "notifications.commentGeneric",
  "notifications.callIncoming", "notifications.callMissed", "notifications.missedBody", "notifications.callBodyVoice",
  "notifications.callBodyVideo", "notifications.requestTitle", "notifications.requestBody", "notifications.groupJoinToastUnnamed",
  "notifications.groupJoinBody", "notifications.securityTitle", "notifications.securityFallback", "notifications.testTitle",
  "notifications.testBodyPush", "notifications.moderationPostHidden", "notifications.moderationCommentHidden",
  "notifications.moderationBodyPush", "notifications.photoConfirmationTitle", "notifications.photoConfirmationBody",
];
/** Messages with placeholders: rendered with `{name}` as the value, which keeps the placeholder. */
const WORKER_TEMPLATES: [MessageKey, string[]][] = [
  ["notifications.replyOne", ["name"]], ["notifications.replyTwo", ["first", "second"]], ["notifications.manualTitle", ["name"]],
  ["notifications.groupMessageBody", ["name", "text"]], ["notifications.likeFrom", ["name"]], ["notifications.quotedPost", ["post"]],
  ["notifications.commentFrom", ["name"]], ["notifications.commentOn", ["post"]], ["notifications.missedVoiceFrom", ["name"]],
  ["notifications.missedVideoFrom", ["name"]], ["notifications.callingFrom", ["name"]],
];
const WORKER_PLURALS: [MessageKey, string[]][] = [
  ["notifications.replyUnknownMany", []], ["notifications.replyTwoMore", ["first", "second"]],
  ["notifications.replyOneMore", ["first"]], ["notifications.likeFromOthers", ["name"]],
];
const PLURAL_SAMPLES = [1, 2, 0, 3, 5, 6, 11, 21, 102, 1_000_000];
let workerCache: WorkerTexts | null = null;
let workerCacheSubscribed = false;
const render = (key: MessageKey, values: Record<string, unknown>) => (t as (key: MessageKey, values: Record<string, unknown>) => string)(key, values);

/** The worker's texts in the current UI language (recomputed after a language change). */
export function workerTexts(): WorkerTexts {
  if (!workerCacheSubscribed) {
    workerCacheSubscribed = true;
    subscribeLanguage(() => { workerCache = null; });
  }
  if (workerCache) return workerCache;
  const lang = language();
  const texts: WorkerTexts = { $lang: lang };
  const name = (key: MessageKey) => key.slice(key.indexOf(".") + 1);
  for (const key of WORKER_PLAIN) {
    const text = render(key, {});
    if (text) texts[name(key)] = text;
  }
  const marks = (fields: string[]) => Object.fromEntries(fields.map((field) => [field, `{${field}}`]));
  for (const [key, fields] of WORKER_TEMPLATES) {
    const text = render(key, marks(fields));
    if (text) texts[name(key)] = text;
  }
  let rules: Intl.PluralRules | null = null;
  try {
    rules = new Intl.PluralRules(lang);
  } catch {
  }
  if (rules) {
    const numbers = new Intl.NumberFormat(lang);
    for (const [key, fields] of WORKER_PLURALS) {
      const forms: Record<string, string> = {};
      for (const category of rules.resolvedOptions().pluralCategories) {
        const sample = PLURAL_SAMPLES.find((n) => rules!.select(n) === category);
        if (sample === undefined) continue;
        const text = render(key, { ...marks(fields), count: sample });
        if (text) forms[category] = text.split(numbers.format(sample)).join("{count}");
      }
      if (forms.other) texts[name(key)] = forms;
    }
  }
  workerCache = texts;
  return texts;
}

let lastWritten = "";
/** Writes the snapshot the service worker reads (only when it changed). */
export async function writeSnapshot(snapshot: ReminderSnapshot) {
  if (typeof indexedDB === "undefined" || pushSupport() !== "push") return;
  const text = JSON.stringify(snapshot);
  if (text === lastWritten) return;
  lastWritten = text;
  try {
    let key = await idb<CryptoKey>("readonly", (store) => store.get("key"));
    if (!key) {
      key = await crypto.subtle.generateKey({ name: "AES-GCM", length: 256 }, false, ["encrypt", "decrypt"]);
      const fresh = key;
      await idb("readwrite", (store) => void store.put(fresh, "key"));
    }
    const iv = crypto.getRandomValues(new Uint8Array(12));
    const sealed = await crypto.subtle.encrypt({ name: "AES-GCM", iv, additionalData: AAD }, key, new TextEncoder().encode(text));
    const b64 = (bytes: Uint8Array) => btoa(String.fromCharCode(...bytes));
    await idb("readwrite", (store) => void store.put({ iv: b64(iv), sealed: b64(new Uint8Array(sealed)) }, "snapshot"));
  } catch {
    lastWritten = "";
  }
}
/** What the service worker showed while SocialHub was closed: `reply:<chat>`, `remind:<id>`. */
export async function takeShown(): Promise<string[]> {
  if (typeof indexedDB === "undefined" || pushSupport() !== "push") return [];
  try {
    const shown = (await idb<string[]>("readonly", (store) => store.get("shown"))) ?? [];
    if (shown.length) await idb("readwrite", (store) => void store.delete("shown"));
    return shown;
  } catch {
    return [];
  }
}
// ---- content notifications (docs/specs/push-notifications.md "Notification keys") ----------

const NOTIFY_DB = "socialhub-notify";
/** The key last registered from this page (registered again after a reload; it replaces). */
let registeredKey = "";

function notifyDb<T>(mode: IDBTransactionMode, run: (store: IDBObjectStore) => IDBRequest | void): Promise<T | undefined> {
  return new Promise((resolve, reject) => {
    const open = indexedDB.open(NOTIFY_DB, 1);
    open.onupgradeneeded = () => open.result.createObjectStore(STORE);
    open.onerror = () => reject(open.error);
    open.onsuccess = () => {
      const tx = open.result.transaction(STORE, mode);
      const request = run(tx.objectStore(STORE));
      tx.oncomplete = () => {
        open.result.close();
        resolve(request ? (request.result as T) : undefined);
      };
      tx.onerror = () => reject(tx.error);
    };
  });
}

/** What the service worker reads (`device`): the private key can derive but never be exported. */
export interface NotificationKeyRecord {
  privateKey: CryptoKey;
  /** Raw 32 bytes. */
  publicKey: Uint8Array;
}

/**
 * This browser's notification key pair (X25519, made once, kept in IndexedDB `socialhub-notify`):
 * resolves to the public key (b64url), or null where the browser has no X25519 (then every
 * content notification uses the generic wording).
 */
export async function notificationKey(): Promise<string | null> {
  if (typeof indexedDB === "undefined" || typeof crypto === "undefined" || !crypto.subtle) return null;
  let record = await notifyDb<NotificationKeyRecord>("readonly", (store) => store.get("device"));
  if (!record) {
    try {
      const pair = (await crypto.subtle.generateKey({ name: "X25519" }, false, ["deriveBits"])) as CryptoKeyPair;
      const publicKey = new Uint8Array(await crypto.subtle.exportKey("raw", pair.publicKey));
      const fresh: NotificationKeyRecord = { privateKey: pair.privateKey, publicKey };
      await notifyDb("readwrite", (store) => void store.put(fresh, "device"));
      record = fresh;
    } catch {
      return null;
    }
  }
  return b64url(new Uint8Array(record.publicKey).buffer);
}

/** Sign-out: the key goes, so previews sealed to it can no longer be opened here. */
export async function clearNotificationKey() {
  registeredKey = "";
  if (typeof indexedDB === "undefined") return;
  await new Promise<void>((resolve) => {
    const request = indexedDB.deleteDatabase(NOTIFY_DB);
    request.onsuccess = request.onerror = request.onblocked = () => resolve();
  });
}

export async function clearSnapshot() {
  lastWritten = "";
  if (typeof indexedDB === "undefined") return;
  await new Promise<void>((resolve) => {
    const request = indexedDB.deleteDatabase(DB);
    request.onsuccess = request.onerror = request.onblocked = () => resolve();
  });
}
