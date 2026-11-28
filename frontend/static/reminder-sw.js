/*
 * SocialHub reminder service worker (docs/specs/chat-reminders.md).
 *
 * Its only job is to show chat reminders while SocialHub is closed. It is not a progressive web
 * app: no fetch handler, no caching, no manifest, no install prompt.
 *
 * The server's push carries only random ids: {"v":1,"reply":[chat ids],"remind":[reminder ids]}.
 * The wording is built here from data this browser keeps (an encrypted snapshot the page writes
 * to IndexedDB: chat names and which reminder id belongs to which chat). Without that data the
 * notification is generic. A notification names the chat or person, never the message.
 * The page words in-app reminders the same way (src/lib/reply-reminders.ts).
 */
const DB = "socialhub-reminders";
const STORE = "kv";
const AAD = new TextEncoder().encode("socialhub-reminder-snapshot-v1");

self.addEventListener("install", () => self.skipWaiting());
self.addEventListener("activate", (event) => event.waitUntil(self.clients.claim()));

function idb(mode, run) {
  return new Promise((resolve, reject) => {
    const open = indexedDB.open(DB, 1);
    open.onupgradeneeded = () => open.result.createObjectStore(STORE);
    open.onerror = () => reject(open.error);
    open.onsuccess = () => {
      const tx = open.result.transaction(STORE, mode);
      const request = run(tx.objectStore(STORE));
      tx.oncomplete = () => {
        open.result.close();
        resolve(request && request.result);
      };
      tx.onerror = () => reject(tx.error);
    };
  });
}
const unb64 = (text) => Uint8Array.from(atob(text), (c) => c.charCodeAt(0));

/** {chats: {id: {title}}, wakes: {reminder id: chat id}} or null. */
async function snapshot() {
  try {
    const key = await idb("readonly", (store) => store.get("key"));
    const sealed = await idb("readonly", (store) => store.get("snapshot"));
    if (!key || !sealed) return null;
    const plain = await crypto.subtle.decrypt({ name: "AES-GCM", iv: unb64(sealed.iv), additionalData: AAD }, key, unb64(sealed.sealed));
    return JSON.parse(new TextDecoder().decode(plain));
  } catch {
    return null;
  }
}

const ids = (value) => (Array.isArray(value) ? value.filter((id) => typeof id === "string" && id.length <= 64).slice(0, 20) : []);

/** Same wording as replyReminderText in src/lib/reply-reminders.ts. */
function replyText(titles) {
  const known = titles.filter(Boolean);
  if (!known.length) return titles.length > 1 ? `${titles.length} chats are waiting for your reply` : "A chat is waiting for your reply";
  if (titles.length === 1) return `Chat with ${known[0]} is waiting for your reply`;
  const [first, second] = known;
  const more = titles.length - Math.min(known.length, 2);
  if (!more) return `${first} and ${second} are waiting for your reply`;
  return second ? `${first}, ${second} and ${more} more are waiting for your reply` : `${first} and ${more} more are waiting for your reply`;
}

async function onPush(event) {
  let data = {};
  try {
    data = event.data ? event.data.json() : {};
  } catch {
    data = {};
  }
  const reply = ids(data.reply);
  const remind = ids(data.remind);
  // An open, visible SocialHub shows the reminder itself (in-app), once.
  const windows = await self.clients.matchAll({ type: "window", includeUncontrolled: true });
  const visible = windows.filter((client) => client.visibilityState === "visible");
  if (visible.length) {
    for (const client of visible) client.postMessage({ type: "socialhub-reminders", reply, remind });
    return;
  }
  const local = await snapshot();
  const chats = (local && local.chats) || {};
  const wakes = (local && local.wakes) || {};
  const shown = [];
  if (reply.length || !remind.length) {
    const titles = (reply.length ? reply : [""]).map((id) => (chats[id] && chats[id].title) || "");
    shown.push(
      self.registration.showNotification("Waiting for your reply", {
        body: replyText(titles),
        tag: "socialhub-reply-reminders",
        data: { chat: reply.length === 1 ? reply[0] : null },
      }),
    );
  }
  for (const wake of remind) {
    const chat = wakes[wake];
    const title = chat && chats[chat] ? chats[chat].title : "";
    shown.push(
      self.registration.showNotification(title ? `Reminder: ${title}` : "Chat reminder", {
        body: title ? "Time to follow up." : "You asked to be reminded about a chat.",
        tag: `chat-reminder-${chat || wake}`,
        data: { chat: chat || null },
      }),
    );
  }
  await Promise.all(shown);
  // Tell the page next time it opens, so it doesn't show these again.
  try {
    const before = (await idb("readonly", (store) => store.get("shown"))) || [];
    const now = [...reply.map((id) => `reply:${id}`), ...remind.map((id) => `remind:${id}`)];
    await idb("readwrite", (store) => store.put([...before, ...now].slice(-200), "shown"));
  } catch {
    /* At worst the page shows it once more. */
  }
}
self.addEventListener("push", (event) => event.waitUntil(onPush(event)));

self.addEventListener("notificationclick", (event) => {
  event.notification.close();
  const chat = event.notification.data && event.notification.data.chat;
  event.waitUntil(
    (async () => {
      const windows = await self.clients.matchAll({ type: "window", includeUncontrolled: true });
      const open = windows[0];
      if (open) {
        await open.focus();
        open.postMessage({ type: "socialhub-open-chat", chat });
        return;
      }
      await self.clients.openWindow(chat ? `/chats?reminder=${encodeURIComponent(chat)}` : "/chats");
    })(),
  );
});
