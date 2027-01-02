/**
 * Chat reminders while SocialHub is open, and the glue to the closed-tab path
 * (docs/specs/chat-reminders.md). The Apple app mirrors this in `ChatReminders.swift`.
 *
 * Two kinds, both named by the chat or person only, never by the message:
 * - Manual reminders (swipe → Remind): due at the time you picked. For accounts they sync
 *   end-to-end encrypted to your other devices and wake this browser through Web Push when it
 *   is closed; guests and the demo keep them in this browser.
 * - Reply reminders: a chat waiting for your reply (someone else wrote last, no manual
 *   reminder), once per wait, after your delay (settings; default 2 days, or off).
 *
 * Checked every second. A due reminder is a browser notification when permission was granted,
 * else an in-app toast with "Open". When this browser is subscribed to push and the tab is in
 * the background, the service worker shows it instead (one notification, not two). A push that
 * arrives while the page is visible comes here as a message and is shown once.
 */
import { demo, notify, saveDemo } from "./demo";
import { sectionForUrl } from "./navigation";
import { HOME } from "./home/switch";
import { dueReminders } from "./chat-actions";
import { openPanel } from "./panels";
import { backend } from "./backend";
import { t } from "#lib/i18n";
import {
  dueReplyReminders,
  isUnanswered,
  loadReplySettings,
  manualBody,
  manualReminderTitle,
  replyReminderText,
  replyTitle,
  replySettings,
  saveReplySettings,
  waitingSinceOf,
} from "./reply-reminders";
import { askPermission, ensurePush, pushState, pushSupport, takeShown, workerTexts, writeSnapshot } from "./web-push";
import { loadNotificationSwitches } from "./notification-settings";
import type { Conversation } from "./types";

type Open = (chatId: string) => void;
let started = false;
let openChat: Open = (id) => openPanel({ kind: "chat", id });
let account = false;
/** Manual reminders this page fired (`chat@time`), so a sync that is still on its way can't fire them twice. */
const fired = new Set<string>();

const accountApi = () => {
  const api = backend().reminders;
  return api?.available() ? api : null;
};

export function startChatReminders(open?: Open) {
  if (open) openChat = open;
  if (started || typeof window === "undefined") return;
  started = true;
  loadReplySettings();
  openFromUrl();
  if (pushSupport() === "push") {
    navigator.serviceWorker.addEventListener("message", (event) => onWorkerMessage(event.data));
    // Permission granted earlier: keep the worker and subscription current, without asking.
    if (Notification.permission === "granted") void ensurePush(accountApi());
    void absorbShown();
    document.addEventListener("visibilitychange", () => {
      if (document.visibilityState === "visible") void absorbShown();
    });
  }
  window.setInterval(tick, 1000);
}

/** A reminder notification opened SocialHub at /chats?reminder=<chat id>. */
function openFromUrl() {
  const url = new URL(window.location.href);
  const chat = url.searchParams.get("reminder");
  if (!chat) return;
  url.searchParams.delete("reminder");
  window.history.replaceState(window.history.state, "", url);
  window.setTimeout(() => openChat(chat), 0);
}

function tick() {
  const now = new Date();
  const api = accountApi();
  if (!!api !== account) {
    account = !!api;
    if (api) void signedIn(api);
  }
  // Demo chats remember when they were first seen waiting (a time for the delay to count from).
  let stamped = false;
  for (const chat of demo.conversations) {
    if (chat.waitingSince === undefined && isUnanswered(chat) && !waitingSinceOf(chat)) {
      chat.waitingStamp = now.toISOString();
      stamped = true;
    } else if (chat.waitingStamp && !isUnanswered(chat)) {
      delete chat.waitingStamp;
      stamped = true;
    }
  }
  const manual = dueReminders(demo.conversations, now).filter((chat) => !fired.has(`${chat.id}@${chat.reminder}`));
  const replies = dueReplyReminders(demo.conversations, now, replySettings.delayMinutes);
  if (manual.length || replies.length) {
    for (const chat of manual) fireManual(chat, api);
    if (replies.length) fireReplies(replies);
    saveDemo();
  } else if (stamped) saveDemo();
  if (pushState.subscribed) {
    void writeSnapshot({
      chats: Object.fromEntries(demo.conversations.map((chat) => [chat.id, { title: chat.title }])),
      wakes: api?.wakes() ?? {},
      texts: workerTexts(),
    });
  }
}

/** Reminders the service worker showed while SocialHub was closed count as shown here. */
async function absorbShown() {
  const shown = await takeShown();
  if (!shown.length) return;
  const api = accountApi();
  const wakes = api?.wakes() ?? {};
  for (const entry of shown) {
    const [kind, id] = entry.split(":");
    if (kind === "remind") {
      const chat = demo.conversations.find((c) => c.id === wakes[id]);
      if (chat?.reminder) fireManual(chat, api, true);
    } else if (kind === "reply") {
      const chat = demo.conversations.find((c) => c.id === id);
      if (chat) chat.replyRemindedFor = waitingSinceOf(chat) ?? undefined;
    }
  }
  saveDemo();
}

async function signedIn(api: NonNullable<ReturnType<typeof accountApi>>) {
  void loadNotificationSwitches();
  await api.refresh().catch(() => {});
  await absorbShown();
  try {
    replySettings.delayMinutes = await api.delay();
    saveReplySettings();
  } catch {
    /* Keep this browser's last known choice. */
  }
  if (typeof Notification !== "undefined" && Notification.permission === "granted") await ensurePush(api);
}

/** In a background tab with a push subscription, the service worker shows it instead. */
const workerShows = () => document.visibilityState === "hidden" && pushState.subscribed;

function show(title: string, body: string, tag: string, chatId: string | null, toast = body) {
  if (typeof Notification !== "undefined" && Notification.permission === "granted") {
    const shown = new Notification(title, { body, tag });
    shown.onclick = () => {
      window.focus();
      if (chatId) openChat(chatId);
    };
    return;
  }
  notify(toast, chatId ? { label: t("notifications.open"), run: () => openChat(chatId) } : undefined);
}

function fireManual(chat: Conversation, api: ReturnType<typeof accountApi>, quiet = false) {
  fired.add(`${chat.id}@${chat.reminder}`);
  chat.reminder = null;
  // Done on every device; reply reminders stay paused until you reply.
  if (api) void api.set(chat.id, null, true).catch(() => {});
  if (!quiet && !workerShows()) {
    const title = manualReminderTitle(chat.title);
    show(title, manualBody(), `chat-reminder-${chat.id}`, chat.id, title);
  }
}

function fireReplies(chats: Conversation[]) {
  for (const chat of chats) chat.replyRemindedFor = waitingSinceOf(chat) ?? undefined;
  if (workerShows()) return;
  // Home shows who waits for an answer.
  if (HOME && sectionForUrl(new URL(location.href)) === "home" && document.visibilityState === "visible") return;
  show(replyTitle(), replyReminderText(chats.map((chat) => chat.title)), "socialhub-reply-reminders", chats.length === 1 ? chats[0].id : null);
}

/** A push arrived while this page is visible (or a notification was clicked). */
function onWorkerMessage(data: unknown) {
  const message = data as { type?: string; reply?: string[]; remind?: string[]; chat?: string | null };
  if (message?.type === "socialhub-open-chat") {
    if (message.chat) openChat(message.chat);
    return;
  }
  // Someone asked to join a group you admin (docs/specs/push-notifications.md): reload the
  // chats so the group shows the request, and say so here (the push named no one).
  if (message?.type === "socialhub-group-join") {
    const chatId = message.chat ?? null;
    void backend().chats?.refresh().catch(() => {});
    const chat = chatId ? demo.conversations.find((entry) => entry.id === chatId) : undefined;
    notify(chat ? t("notifications.groupJoinToast", { name: chat.title }) : t("notifications.groupJoinToastUnnamed"), chatId ? { label: t("notifications.open"), run: () => openChat(chatId) } : undefined);
    return;
  }
  if (message?.type !== "socialhub-reminders") return;
  const api = accountApi();
  const wakes = api?.wakes() ?? {};
  const manual = (message.remind ?? [])
    .map((wake) => demo.conversations.find((chat) => chat.id === wakes[wake]))
    .filter((chat): chat is Conversation => !!chat?.reminder);
  for (const chat of manual) fireManual(chat, api);
  // Skip waits this page already reminded about (its own timer may have been first).
  const replies = (message.reply ?? [])
    .map((id) => demo.conversations.find((chat) => chat.id === id))
    .filter((chat): chat is Conversation => !!chat && !chat.reminder && chat.replyRemindedFor !== (waitingSinceOf(chat) ?? undefined));
  if (replies.length) fireReplies(replies);
  if (manual.length || replies.length) saveDemo();
}

/**
 * The first reminder you set, or turning reply reminders on: ask for notification permission
 * here (in context), then subscribe this browser for an account. Never called on page load.
 */
export async function askNotificationPermission() {
  if (typeof Notification === "undefined" || Notification.permission !== "default") return;
  if (await askPermission()) await ensurePush(accountApi());
}

/** Settings: the reply reminder delay (null: off), on all your devices for an account. */
export async function setReplyDelay(minutes: number | null) {
  replySettings.delayMinutes = minutes;
  saveReplySettings();
  const api = accountApi();
  if (api) await api.setDelay(minutes);
  if (minutes !== null) await askNotificationPermission();
}

/** Settings: "Allow notifications". */
export async function allowNotifications() {
  if (await askPermission()) await ensurePush(accountApi());
}

/** Swipe → Remind, the chip, or "Cancel reminder": here and (accounts) on every device. */
export async function setChatReminder(chat: Conversation, at: Date | null) {
  chat.reminder = at ? at.toISOString() : null;
  saveDemo();
  const api = accountApi();
  if (api) await api.set(chat.id, chat.reminder);
}
