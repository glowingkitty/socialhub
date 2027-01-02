/*
 * SocialHub reminder service worker (docs/specs/chat-reminders.md).
 *
 * This worker handles notification delivery and clicks. Navigation stays on the network.
 * The only fetch it answers is the Web Share Target's POST to /share-target (sharing into
 * SocialHub, docs/specs/share-extension.md): the form goes into the `socialhub-share` cache and
 * the app opens it at /?share=<id>. Keep every other fetch and Cache Storage out of this worker.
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
// Content notifications: HPKE open and wording (shared with the unit spec). Without it every
// content push still shows, generically.
try {
  importScripts("/notification-seal.js");
} catch {
  /* Generic wording below. */
}

self.addEventListener("install", () => self.skipWaiting());
self.addEventListener("activate", (event) => event.waitUntil(self.clients.claim()));

// Web Share Target (manifest `share_target`). The shared form is kept sealed (AES-GCM under a
// non-extractable key in IndexedDB `socialhub-share-v2`, the scheme of src/lib/secure-store.ts)
// until the page reads and deletes it (src/lib/share-intake.ts `takeCachedShare`); entries older
// than a day are dropped here. Builds before 19 Dec 2026 kept it in clear in the
// `socialhub-share` cache, which is deleted.
const SHARE_DB = "socialhub-share-v2";
const SHARE_LIFETIME = 24 * 60 * 60 * 1000;
function shareDb() {
  return new Promise((resolve, reject) => {
    const open = indexedDB.open(SHARE_DB, 1);
    open.onupgradeneeded = () => {
      open.result.createObjectStore("keys");
      open.result.createObjectStore("items");
    };
    open.onsuccess = () => resolve(open.result);
    open.onerror = () => reject(open.error);
  });
}
function shareTx(db, store, mode, run) {
  return new Promise((resolve, reject) => {
    const tx = db.transaction(store, mode);
    const request = run(tx.objectStore(store));
    tx.oncomplete = () => resolve(request && request.result);
    tx.onerror = tx.onabort = () => reject(tx.error);
  });
}
async function receiveShare(request) {
  const id = crypto.randomUUID();
  try {
    const form = await request.formData();
    const kept = new FormData();
    for (const name of ["title", "text", "url"]) {
      const value = form.get(name);
      if (typeof value === "string" && value) kept.set(name, value);
    }
    for (const file of form.getAll("files").slice(0, 10)) {
      if (file instanceof File && file.size) kept.append("files", file, file.name);
    }
    const body = new Response(kept);
    const type = body.headers.get("content-type") || "";
    const plain = await body.arrayBuffer();
    const db = await shareDb();
    try {
      let key = await shareTx(db, "keys", "readonly", (s) => s.get("share"));
      if (!key) {
        key = await crypto.subtle.generateKey({ name: "AES-GCM", length: 256 }, false, ["encrypt", "decrypt"]);
        await shareTx(db, "keys", "readwrite", (s) => void s.put(key, "share"));
      }
      const iv = crypto.getRandomValues(new Uint8Array(12));
      const aad = new TextEncoder().encode(`socialhub-share:${id}`);
      const data = await crypto.subtle.encrypt({ name: "AES-GCM", iv, additionalData: aad }, key, plain);
      const typeIv = crypto.getRandomValues(new Uint8Array(12));
      const sealedType = await crypto.subtle.encrypt({ name: "AES-GCM", iv: typeIv, additionalData: aad }, key, new TextEncoder().encode(type));
      const now = Date.now();
      const rows = (await shareTx(db, "items", "readonly", (s) => s.getAll())) || [];
      const keys = (await shareTx(db, "items", "readonly", (s) => s.getAllKeys())) || [];
      for (let i = 0; i < keys.length; i++) {
        if (!rows[i]?.at || now - rows[i].at > SHARE_LIFETIME) await shareTx(db, "items", "readwrite", (s) => void s.delete(keys[i]));
      }
      await shareTx(db, "items", "readwrite", (s) => void s.put({ at: now, iv, data, typeIv, type: sealedType }, id));
    } finally {
      db.close();
    }
  } catch {
    // The app says the share couldn't be read (no entry).
  }
  return Response.redirect(`/?share=${id}#chats`, 303);
}
self.addEventListener("activate", (event) => event.waitUntil(caches.delete("socialhub-share").catch(() => {})));
self.addEventListener("fetch", (event) => {
  const { request } = event;
  if (request.method !== "POST") return;
  const url = new URL(request.url);
  if (url.origin !== self.location.origin || url.pathname !== "/share-target") return;
  event.respondWith(receiveShare(request));
});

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

/** {chats: {id: {title}}, wakes: {reminder id: chat id}, texts} or null. */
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

/**
 * The notification texts in the person's UI language: the page writes them into the snapshot
 * (src/lib/web-push.ts `workerTexts`, re-sent after a language change). Without them (no snapshot
 * yet, an older page) the English texts written here are used. `tr(key, english, values)`:
 * `{name}` placeholders; a plural message has one template per CLDR category, `{count}` the number.
 */
function translator(texts) {
  const own = texts && typeof texts === "object" ? texts : {};
  const lang = typeof own.$lang === "string" ? own.$lang : "en";
  let rules = null;
  let numbers = null;
  try {
    rules = new Intl.PluralRules(lang);
    numbers = new Intl.NumberFormat(lang);
  } catch {
    rules = null;
    numbers = null;
  }
  return (key, english, values) => {
    const v = values || {};
    let text = own[key];
    const plural = !!text && typeof text === "object";
    if (plural) text = (rules && typeof v.count === "number" && text[rules.select(v.count)]) || text.other;
    if (typeof text !== "string" || !text) text = english;
    return text.replace(/\{(\w+)\}/g, (match, name) => {
      if (!(name in v)) return match;
      if (name === "count" && plural && numbers && typeof v.count === "number") return numbers.format(v.count);
      return String(v[name]);
    });
  };
}
async function texts() {
  const local = await snapshot();
  return translator(local && local.texts);
}

const ids = (value) => (Array.isArray(value) ? value.filter((id) => typeof id === "string" && id.length <= 64).slice(0, 20) : []);

/** Same wording as replyReminderText in src/lib/reply-reminders.ts. */
function replyText(titles, tr) {
  const known = titles.filter(Boolean);
  if (!known.length) {
    return titles.length > 1
      ? tr("replyUnknownMany", "{count} chats are waiting for your reply", { count: titles.length })
      : tr("replyUnknownOne", "A chat is waiting for your reply");
  }
  if (titles.length === 1) return tr("replyOne", "Chat with {name} is waiting for your reply", { name: known[0] });
  const [first, second] = known;
  const more = titles.length - Math.min(known.length, 2);
  if (!more) return tr("replyTwo", "{first} and {second} are waiting for your reply", { first, second });
  return second
    ? tr("replyTwoMore", "{first}, {second} and {count} more are waiting for your reply", { first, second, count: more })
    : tr("replyOneMore", "{first} and {count} more are waiting for your reply", { first, count: more });
}

async function onPush(event) {
  let data = {};
  try {
    data = event.data ? event.data.json() : {};
  } catch {
    data = {};
  }
  if (data && data.call && typeof data.call === "object") return onCallPush(data.call);
  if (data && data.message && typeof data.message === "object") return onMessagePush(data.message);
  if (data && data.like && typeof data.like === "object") return onActivityPush("like", data.like);
  if (data && data.comment && typeof data.comment === "object") return onActivityPush("comment", data.comment);
  if (data && data.event_rush && typeof data.event_rush === "object") return onEventRushPush(data.event_rush);
  if (data && data.request === true) return onRequestPush();
  if (data && data.group_join_request === true) return onGroupJoinPush(data.chat);
  if (data && data.test === true) return onTestPush();
  if (data && data.security && typeof data.security === "object") return onSecurityPush(data.security);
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
  const tr = translator(local && local.texts);
  const shown = [];
  if (reply.length || !remind.length) {
    const titles = (reply.length ? reply : [""]).map((id) => (chats[id] && chats[id].title) || "");
    shown.push(
      self.registration.showNotification(tr("replyTitle", "Waiting for your reply"), {
        body: replyText(titles, tr),
        tag: "socialhub-reply-reminders",
        data: { chat: reply.length === 1 ? reply[0] : null },
      }),
    );
  }
  for (const wake of remind) {
    const chat = wakes[wake];
    const title = chat && chats[chat] ? chats[chat].title : "";
    shown.push(
      self.registration.showNotification(title ? tr("manualTitle", "Reminder: {name}", { name: title }) : tr("manualTitleUnnamed", "Chat reminder"), {
        body: title ? tr("manualBody", "Time to follow up.") : tr("manualBodyUnnamed", "You asked to be reminded about a chat."),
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
  if (missed && visible) return;
  const local = await snapshot();
  const title = chat && local && local.chats && local.chats[chat] ? local.chats[chat].title : "";
  const tr = translator(local && local.texts);
  // The caller's name sealed to this browser, else the chat's name from the snapshot.
  const preview = await openSealed(call.sealed);
  const shown = format(missed ? "missed" : "call", { id, chat, media: video ? "video" : "voice", group: call.group === true }, preview, title, tr);
  if (missed) {
    const ringing = await self.registration.getNotifications({ tag: `call-${id}` });
    ringing.forEach((n) => n.close());
    await show(shown);
    return;
  }
  // Answer (Join for a group call) / Decline right on the notification where the browser can.
  const actions = typeof Notification !== "undefined" && (Notification.maxActions || 0) >= 2
    ? [{ action: "answer", title: call.group === true ? tr("callJoin", "Join") : tr("callAnswer", "Answer") }, { action: "decline", title: tr("callDecline", "Decline") }]
    : undefined;
  await show(shown, actions);
}

// ---- content notifications (docs/specs/push-notifications.md "Content notifications") ----

/** This browser's notification key (web-push.ts `notificationKey`), or null. */
function notifyKey() {
  return new Promise((resolve) => {
    try {
      const open = indexedDB.open("socialhub-notify", 1);
      open.onupgradeneeded = () => open.result.createObjectStore(STORE);
      open.onerror = () => resolve(null);
      open.onsuccess = () => {
        const get = open.result.transaction(STORE).objectStore(STORE).get("device");
        get.onsuccess = () => {
          open.result.close();
          resolve(get.result || null);
        };
        get.onerror = () => {
          open.result.close();
          resolve(null);
        };
      };
    } catch {
      resolve(null);
    }
  });
}
/** The opened preview, or null (no key, no preview, or it can't be opened: generic wording). */
async function openSealed(sealed) {
  const lib = self.SocialHubNotify;
  if (!lib || typeof sealed !== "string" || !sealed) return null;
  const key = await notifyKey();
  if (!key || !key.privateKey || !key.publicKey) return null;
  return lib.openPreview(key.privateKey, new Uint8Array(key.publicKey), sealed);
}
const GENERIC = {
  message: ["newMessage", "New message"],
  like: ["likeGeneric", "Someone liked your post"],
  comment: ["commentGeneric", "New comment on your post"],
  call: ["callIncoming", "Incoming call"],
  missed: ["callMissed", "Missed call"],
};
function format(kind, push, preview, known, tr) {
  if (self.SocialHubNotify) return self.SocialHubNotify.format(kind, push, preview, known, tr);
  const generic = GENERIC[kind];
  return { title: generic ? tr(generic[0], generic[1]) : "SocialHub", body: "", data: { chat: push && typeof push.chat === "string" ? push.chat : null } };
}
function show(shown, actions) {
  const options = { body: shown.body, data: shown.data };
  if (shown.tag) options.tag = shown.tag;
  if (shown.tag && shown.renotify) options.renotify = true;
  if (shown.requireInteraction) options.requireInteraction = true;
  if (actions) options.actions = actions;
  return self.registration.showNotification(shown.title, options);
}

/**
 * A new 1:1 or group message. A visible SocialHub page loads it and shows its in-app banner
 * (not for the chat that is open); otherwise the notification names sender and text when the
 * preview opens, generically when it doesn't. Never dropped.
 */
async function onMessagePush(message) {
  const chat = opaque(message.chat) ? message.chat : null;
  const windows = await self.clients.matchAll({ type: "window", includeUncontrolled: true });
  for (const client of windows) client.postMessage({ type: "socialhub-message", chat });
  if (windows.some((client) => client.visibilityState === "visible")) return;
  const preview = await openSealed(message.sealed);
  await show(format("message", { chat, group: message.group === true, message_id: message.message_id }, preview, "", await texts()));
}

/** Likes (grouped per post: the newer one replaces the older) and comments on your posts. */
async function onActivityPush(kind, push) {
  const windows = await self.clients.matchAll({ type: "window", includeUncontrolled: true });
  for (const client of windows) client.postMessage({ type: "socialhub-activity", kind, post: opaque(push.post) ? push.post : null });
  const preview = await openSealed(push.sealed);
  await show(format(kind, push, preview, "", await texts()));
}
/** Many new guests ask to join your event: the number of people waiting, no names. */
async function onEventRushPush(push) {
  const text = typeof push.text === "string" ? push.text.slice(0, 200) : "";
  if (!text) return;
  await self.registration.showNotification(text, {
    tag: `event-rush-${opaque(push.post) ? push.post : "event"}`,
    data: { requests: opaque(push.post) ? push.post : null, href: "/events" },
  });
}
/**
 * A new connection request (docs/specs/invite-links.md). The push names no one; an open page
 * loads the request itself and shows its in-app banner.
 */
// Message requests arrive quietly (owner, 6 Dec 2026): the server sends no push for them.
async function onRequestPush() {
  const windows = await self.clients.matchAll({ type: "window", includeUncontrolled: true });
  for (const client of windows) client.postMessage({ type: "socialhub-request" });
  if (windows.some((client) => client.visibilityState === "visible")) return;
  const tr = await texts();
  await self.registration.showNotification(tr("requestTitle", "New connection request"), {
    body: tr("requestBody", "Someone says you’ve met. Open People to see who it is."),
    tag: "connection-request",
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
  const tr = await texts();
  await self.registration.showNotification(tr("groupJoinToastUnnamed", "Someone asked to join your group"), {
    body: tr("groupJoinBody", "Open the group to accept or decline."),
    tag: id ? `group-join-${id}` : "group-join",
    data: { chat: id },
  });
}

/**
 * A security alert (docs/specs/account-security.md): a new device, a key release, a changed
 * password, passkey or recovery key. The text is short and plain (no IP or location); always
 * shown, also while SocialHub is open, and it opens Settings → Security.
 */
async function onSecurityPush(security) {
  const text = typeof security.text === "string" ? security.text.slice(0, 300) : "";
  const tr = await texts();
  await self.registration.showNotification(tr("securityTitle", "Security alert"), {
    body: text || tr("securityFallback", "Something changed on your account. Open Settings > Security."),
    tag: "socialhub-security",
    data: { href: "/?settings=security" },
  });
}
/** Settings → "Send test notification": always shown, also while SocialHub is open. */
async function onTestPush() {
  const tr = await texts();
  await self.registration.showNotification(tr("testTitle", "Test notification"), {
    body: tr("testBodyPush", "Notifications reach this browser."),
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
  const frozen = moderation.kind === "account_frozen";
  const message = moderation.kind === "message_strike";
  const windows = await self.clients.matchAll({ type: "window", includeUncontrolled: true });
  const visible = windows.filter((client) => client.visibilityState === "visible");
  for (const client of windows) client.postMessage({ type: "socialhub-moderation", notice });
  if (visible.length) return;
  const href = !comment && !frozen && !message && post
    ? `/profile/own/posts/${encodeURIComponent(post)}?${notice ? `notice=${encodeURIComponent(notice)}&` : ""}comments=0#posts`
    : "/?moderation=status";
  const tr = await texts();
  await self.registration.showNotification(frozen ? tr("moderationFrozen", "Your account is frozen") : comment ? tr("moderationCommentHidden", "Your comment was hidden") : message ? tr("moderationMessage", "One of your messages breaks the guidelines") : tr("moderationPostHidden", "Your post was hidden"), {
    body: frozen ? tr("moderationFrozenBody", "See why, and what you can do.") : tr("moderationBodyPush", "It breaks the community guidelines. Tap to see why and to appeal."),
    tag: `moderation-${notice || post || "notice"}`,
    data: { href },
  });
}
self.addEventListener("push", (event) => event.waitUntil(onPush(event)));

self.addEventListener("notificationclick", (event) => {
  event.notification.close();
  const chat = event.notification.data && event.notification.data.chat;
  const call = event.notification.data && event.notification.data.call;
  // A ringing call's Answer / Decline: the page answers or declines it (calls/real.ts).
  if (call && (event.action === "answer" || event.action === "decline")) {
    event.waitUntil(
      (async () => {
        const windows = await self.clients.matchAll({ type: "window", includeUncontrolled: true });
        const open = windows[0];
        if (open) {
          if (event.action === "answer") await open.focus();
          open.postMessage({ type: "socialhub-call-action", action: event.action, call, chat });
          return;
        }
        const query = new URLSearchParams({ call, call_action: event.action });
        if (chat) query.set("reminder", chat);
        await self.clients.openWindow(`/chats?${query}`);
      })(),
    );
    return;
  }
  // People who want to join your event: the host's list opens (lib/host-requests.ts).
  const requests = event.notification.data && event.notification.data.requests;
  if (requests) {
    event.waitUntil(
      (async () => {
        const windows = await self.clients.matchAll({ type: "window", includeUncontrolled: true });
        if (windows[0]) {
          await windows[0].focus();
          windows[0].postMessage({ type: "socialhub-open-requests", event: requests });
          return;
        }
        await self.clients.openWindow(`/events?requests=${encodeURIComponent(requests)}`);
      })(),
    );
    return;
  }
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
