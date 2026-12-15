import { lastMatchingMessage } from "#lib/message-presentation";
/**
 * Reply reminders: a chat where someone else wrote last waits for your reply. Unless the chat
 * has a manual reminder (swipe → Remind), you're reminded once per wait after a delay you
 * choose (default 2 days, or off). Docs: docs/specs/chat-reminders.md.
 *
 * Privacy: reminders name the chat or person, never the message. For accounts the server knows
 * only that a chat waits and since when (message metadata it already has); the wording is
 * built on the device. The Apple app mirrors this in `ReplyReminders.swift` (SocialHubKit).
 */
import { t } from "#lib/i18n";
import { observable } from "./store";
import type { Conversation } from "./types";
import type { PushSupport } from "./web-push";

export const DEFAULT_DELAY_MINUTES = 2 * 24 * 60;
export const DELAY_CHOICES: { minutes: number | null }[] = [
  { minutes: null },
  { minutes: 60 },
  { minutes: 24 * 60 },
  { minutes: 2 * 24 * 60 },
  { minutes: 3 * 24 * 60 },
  { minutes: 7 * 24 * 60 },
];

/** The chosen delay; `null` is off. Accounts keep it on the server (all their devices). */
export const replySettings = observable({ delayMinutes: DEFAULT_DELAY_MINUTES as number | null });
const KEY = "socialhub-reply-reminders-v1";

export function loadReplySettings() {
  try {
    const saved = JSON.parse(localStorage.getItem(KEY) || "{}");
    if (saved.delayMinutes === null || DELAY_CHOICES.some(({ minutes }) => minutes === saved.delayMinutes)) {
      replySettings.delayMinutes = saved.delayMinutes;
    }
  } catch {
    /* The default applies when browser storage is unavailable. */
  }
}
export function saveReplySettings() {
  try {
    localStorage.setItem(KEY, JSON.stringify({ delayMinutes: replySettings.delayMinutes }));
  } catch {
    /* Keep the in-memory choice. */
  }
}
/** "Off", "After 1 hour", "After 2 days", "After 1 week" (Apple `ReplyReminders.label`). */
export function delayLabel(minutes: number | null) {
  if (minutes === null) return t("common.off");
  if (minutes > 0 && minutes % (7 * 24 * 60) === 0) return t("notifications.delayWeeks", { count: minutes / (7 * 24 * 60) });
  if (minutes > 0 && minutes % (24 * 60) === 0) return t("notifications.delayDays", { count: minutes / (24 * 60) });
  if (minutes > 0 && minutes % 60 === 0) return t("notifications.delayHours", { count: minutes / 60 });
  return t("notifications.delayMinutes", { count: minutes });
}

/** Someone else wrote last (account chats: the server says so). */
export function isUnanswered(chat: Conversation) {
  if (chat.waitingSince !== undefined) return chat.waitingSince !== null;
  const last = lastMatchingMessage(chat.messages, (message) => !message.messageSummary);
  return !!last && last.authorId !== "me";
}

/** When the wait began: the first message after your last one, or when this device first saw it. */
export function waitingSinceOf(chat: Conversation): string | null {
  if (chat.waitingSince !== undefined) return chat.waitingSince;
  if (!isUnanswered(chat)) return null;
  let since: string | undefined;
  for (const message of chat.messages) {
    if (message.authorId === "me") since = undefined;
    else since ??= message.sentAt ?? "";
  }
  return since || chat.waitingStamp || null;
}

/** Chats to remind about at `now`: waiting past the delay, no manual reminder, not yet reminded. */
export function dueReplyReminders<T extends Conversation>(chats: T[], now: Date, delayMinutes: number | null): T[] {
  if (delayMinutes === null) return [];
  return chats.filter((chat) => {
    if (chat.reminder || !isUnanswered(chat)) return false;
    const since = waitingSinceOf(chat);
    if (!since || chat.replyRemindedFor === since) return false;
    return Date.parse(since) + delayMinutes * 60_000 <= now.getTime();
  });
}

/**
 * "Chat with Christopher is waiting for your reply", "Christopher and Anthony are waiting for
 * your reply", "Christopher, Anthony and 2 more are waiting for your reply". Names only, never
 * message text. The service worker (`static/reminder-sw.js`) words it the same way.
 */
export function replyReminderText(titles: string[]) {
  const known = titles.filter(Boolean);
  if (!known.length) return titles.length > 1 ? t("notifications.replyUnknownMany", { count: titles.length }) : t("notifications.replyUnknownOne");
  if (titles.length === 1) return t("notifications.replyOne", { name: known[0] });
  const [first, second] = known;
  const more = titles.length - Math.min(known.length, 2);
  if (!more) return t("notifications.replyTwo", { first, second });
  return second ? t("notifications.replyTwoMore", { first, second, count: more }) : t("notifications.replyOneMore", { first, count: more });
}
export const replyTitle = () => t("notifications.replyTitle");
/** Manual reminders: the chat's name in the title, a fixed body (no message text). */
export const manualReminderTitle = (title: string) => (title ? t("notifications.manualTitle", { name: title }) : t("notifications.manualTitleUnnamed"));
export const manualBody = () => t("notifications.manualBody");

export type ReminderMode = "demo" | "guest" | "account";
/** Settings: the note under the reply reminder setting, and whether "Allow notifications" is offered. */
export function reminderStatus(p: { delayMinutes: number | null; support: PushSupport; permission: NotificationPermission | "unsupported"; mode: ReminderMode; subscribed: boolean }): { note: string; allow: boolean } {
  if (p.delayMinutes === null) return { note: t("notifications.statusOff"), allow: false };
  if (p.support === "ios")
    return {
      note: t("notifications.statusIos"),
      allow: false,
    };
  if (p.support === "none") return { note: t("notifications.statusNoPush"), allow: false };
  if (p.permission === "denied")
    return { note: t("notifications.statusBlocked"), allow: false };
  if (p.permission === "default")
    return {
      note: p.mode === "account" ? t("notifications.statusAllowAccount") : t("notifications.statusAllowGuest"),
      allow: true,
    };
  if (p.mode === "demo") return { note: t("notifications.statusDemo"), allow: false };
  if (p.mode === "guest") return { note: t("notifications.statusGuest"), allow: false };
  return p.subscribed
    ? { note: t("notifications.statusSubscribed"), allow: false }
    : { note: t("notifications.statusOpenOnly"), allow: false };
}

