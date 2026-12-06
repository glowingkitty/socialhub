/**
 * Browser notifications for chat reminders (docs/specs/chat-reminders.md): permission, the
 * reminder service worker, the Web Push subscription and the encrypted snapshot the worker
 * words notifications from.
 *
 * - Permission is asked only in context: when you set your first reminder, turn reply
 *   reminders on, or tap "Allow notifications" in settings. Never on page load.
 * - No progressive web app: no manifest or install prompt. Desktop Chrome, Edge, Firefox and
 *   Safari deliver push to an ordinary website with a service worker. iOS/iPadOS Safari only
 *   does so for home-screen web apps, so there reminders show while SocialHub is open
 *   (the Apple app covers iPhone and iPad).
 * - Only signed-up accounts subscribe (the server needs to know where to send the wake-up).
 *   Guests and the demo get reminders while the page is open.
 * - The snapshot holds chat names and which reminder id belongs to which chat, encrypted with a
 *   non-extractable AES-GCM key kept in this origin's IndexedDB (like the core's master key
 *   wrap), so it is not readable as plain text on disk. It is deleted on sign-out.
 */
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
export async function clearSnapshot() {
  lastWritten = "";
  if (typeof indexedDB === "undefined") return;
  await new Promise<void>((resolve) => {
    const request = indexedDB.deleteDatabase(DB);
    request.onsuccess = request.onerror = request.onblocked = () => resolve();
  });
}
