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
  if (data && data.call && typeof data.call === "object") return onCallPush(data.call);
  if (data && data.request === true) return onRequestPush();
  if (data && data.message_request === true) return onRequestPush(true);
  if (data && data.group_join_request === true) return onGroupJoinPush(data.chat);
  if (data && data.test === true) return onTestPush();
  if (data && data.moderation && typeof data.moderation === "object") return onModerationPush(data.moderation);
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
/**
 * Calls (docs/specs/calls.md): the push holds only the call id, chat id, voice or video and
 * ringing or missed. A visible SocialHub page rings by itself (it is told to look now); otherwise
 * a notification names the caller from this device's encrypted chat snapshot.
 */
const validId = (value) => typeof value === "string" && /^[0-9a-f-]{36}$/.test(value);
async function onCallPush(call) {
  const id = validId(call.id) ? call.id : null;
  const chat = validId(call.chat) ? call.chat : null;
  const missed = call.state === "missed";
  const video = call.media === "video";
  const windows = await self.clients.matchAll({ type: "window", includeUncontrolled: true });
  for (const client of windows) client.postMessage({ type: "socialhub-call", id, chat, state: missed ? "missed" : "ringing" });
  const visible = windows.some((client) => client.visibilityState === "visible");
  if (visible && !missed) return;
  const local = await snapshot();
  const title = chat && local && local.chats && local.chats[chat] ? local.chats[chat].title : "";
  const kind = video ? "video call" : "voice call";
  if (missed) {
    if (visible) return;
    const ringing = await self.registration.getNotifications({ tag: `call-${id}` });
    ringing.forEach((n) => n.close());
    await self.registration.showNotification(title ? `Missed ${kind} from ${title}` : `Missed ${kind}`, {
      body: "Tap to open the chat.",
      tag: `call-missed-${id}`,
      data: { chat },
    });
    return;
  }
  await self.registration.showNotification(title ? `${title} is calling` : `Incoming ${kind}`, {
    body: `End-to-end encrypted ${kind}. Open SocialHub to answer.`,
    tag: `call-${id}`,
    requireInteraction: true,
    renotify: true,
    data: { chat, call: id },
  });
}
/**
 * A new connection request (docs/specs/invite-links.md). The push names no one; an open page
 * loads the request itself and shows its in-app banner.
 */
async function onRequestPush(message = false) {
  const windows = await self.clients.matchAll({ type: "window", includeUncontrolled: true });
  for (const client of windows) client.postMessage({ type: "socialhub-request" });
  if (windows.some((client) => client.visibilityState === "visible")) return;
  // A message request (docs/specs/message-requests.md): also nameless; People shows who it is.
  await self.registration.showNotification(message ? "New message request" : "New connection request", {
    body: message ? "Someone wants to message you. Open People to read it." : "Someone says you’ve met. Open People to see who it is.",
    tag: message ? "message-request" : "connection-request",
    data: { people: true },
  });
}

/**
 * Someone asked to join a group you admin (docs/specs/push-notifications.md). The push names no
 * one and carries the chat id only; an open page refreshes the group and shows its own banner,
 * otherwise the notification opens the group, where the requests are.
 */
async function onGroupJoinPush(chat) {
  const id = typeof chat === "string" && /^[A-Za-z0-9_-]{1,64}$/.test(chat) ? chat : null;
  const windows = await self.clients.matchAll({ type: "window", includeUncontrolled: true });
  for (const client of windows) client.postMessage({ type: "socialhub-group-join", chat: id });
  if (windows.some((client) => client.visibilityState === "visible")) return;
  await self.registration.showNotification("Someone asked to join your group", {
    body: "Open the group to accept or decline.",
    tag: id ? `group-join-${id}` : "group-join",
    data: { chat: id },
  });
}
/** Settings → "Send test notification": always shown, also while SocialHub is open. */
async function onTestPush() {
  await self.registration.showNotification("Test notification", {
    body: "Notifications reach this browser.",
    tag: "socialhub-test",
    data: { href: "/" },
  });
}

/**
 * A post or comment of yours was reported and hidden (docs/specs/posting.md "Strikes"). The push
 * holds only ids, never the content, the category or who reported it. A visible page shows its
 * own in-app notice; otherwise one notification opens the post on your own profile.
 */
const opaque = (value) => typeof value === "string" && /^[A-Za-z0-9_-]{1,64}$/.test(value);
async function onModerationPush(moderation) {
  const notice = opaque(moderation.notice) ? moderation.notice : null;
  const post = opaque(moderation.post) ? moderation.post : null;
  const comment = moderation.kind === "comment_hidden";
  const windows = await self.clients.matchAll({ type: "window", includeUncontrolled: true });
  const visible = windows.filter((client) => client.visibilityState === "visible");
  for (const client of windows) client.postMessage({ type: "socialhub-moderation", notice });
  if (visible.length) return;
  const href = !comment && post
    ? `/profile/own/posts/${encodeURIComponent(post)}?${notice ? `notice=${encodeURIComponent(notice)}&` : ""}comments=0#posts`
    : "/?moderation=status";
  await self.registration.showNotification(comment ? "Your comment was hidden" : "Your post was hidden", {
    body: "It breaks the community guidelines. Tap to see why and to appeal.",
    tag: `moderation-${notice || post || "notice"}`,
    data: { href },
  });
}
self.addEventListener("push", (event) => event.waitUntil(onPush(event)));

self.addEventListener("notificationclick", (event) => {
  event.notification.close();
  const chat = event.notification.data && event.notification.data.chat;
  if (event.notification.data && event.notification.data.people) {
    event.waitUntil(
      (async () => {
        const windows = await self.clients.matchAll({ type: "window", includeUncontrolled: true });
        if (windows[0]) {
          await windows[0].focus();
          windows[0].postMessage({ type: "socialhub-open-people" });
          return;
        }
        await self.clients.openWindow("/#people");
      })(),
    );
    return;
  }
  const href = event.notification.data && typeof event.notification.data.href === "string" && event.notification.data.href.startsWith("/")
    ? event.notification.data.href : null;
  event.waitUntil(
    (async () => {
      const windows = await self.clients.matchAll({ type: "window", includeUncontrolled: true });
      const open = windows[0];
      if (href) {
        if (open) {
          await open.focus();
          open.postMessage({ type: "socialhub-open-href", href });
          return;
        }
        await self.clients.openWindow(href);
        return;
      }
      if (open) {
        await open.focus();
        open.postMessage({ type: "socialhub-open-chat", chat });
        return;
      }
      await self.clients.openWindow(chat ? `/chats?reminder=${encodeURIComponent(chat)}` : "/chats");
    })(),
  );
});
