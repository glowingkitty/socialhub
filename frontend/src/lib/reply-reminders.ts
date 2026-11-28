/**
 * Reply reminders: a chat where someone else wrote last waits for your reply. Unless the chat
 * has a manual reminder (swipe → Remind), you're reminded once per wait after a delay you
 * choose (default 2 days, or off). Docs: docs/specs/chat-reminders.md.
 *
 * Privacy: reminders name the chat or person, never the message. For accounts the server knows
 * only that a chat waits and since when (message metadata it already has); the wording is
 * built on the device. The Apple app mirrors this in `ReplyReminders.swift` (SocialHubKit).
 */
import { observable } from "./store";
import type { Conversation } from "./types";
import type { PushSupport } from "./web-push";

export const DEFAULT_DELAY_MINUTES = 2 * 24 * 60;
export const DELAY_CHOICES: { minutes: number | null; label: string }[] = [
  { minutes: null, label: "Off" },
  { minutes: 60, label: "After 1 hour" },
  { minutes: 24 * 60, label: "After 1 day" },
  { minutes: 2 * 24 * 60, label: "After 2 days" },
  { minutes: 3 * 24 * 60, label: "After 3 days" },
  { minutes: 7 * 24 * 60, label: "After 1 week" },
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
export function delayLabel(minutes: number | null) {
  return DELAY_CHOICES.find((choice) => choice.minutes === minutes)?.label ?? `After ${minutes} minutes`;
}

/** Someone else wrote last (account chats: the server says so). */
export function isUnanswered(chat: Conversation) {
  if (chat.waitingSince !== undefined) return chat.waitingSince !== null;
  const last = chat.messages.at(-1);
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
  if (!known.length) return titles.length > 1 ? `${titles.length} chats are waiting for your reply` : "A chat is waiting for your reply";
  if (titles.length === 1) return `Chat with ${known[0]} is waiting for your reply`;
  const [first, second] = known;
  const more = titles.length - Math.min(known.length, 2);
  if (!more) return `${first} and ${second} are waiting for your reply`;
  return second ? `${first}, ${second} and ${more} more are waiting for your reply` : `${first} and ${more} more are waiting for your reply`;
}
export const REPLY_TITLE = "Waiting for your reply";
/** Manual reminders: the chat's name in the title, a fixed body (no message text). */
export const manualReminderTitle = (title: string) => (title ? `Reminder: ${title}` : "Chat reminder");
export const MANUAL_BODY = "Time to follow up.";

export type ReminderMode = "demo" | "guest" | "account";
/** Settings: the note under the reply reminder setting, and whether "Allow notifications" is offered. */
export function reminderStatus(p: { delayMinutes: number | null; support: PushSupport; permission: NotificationPermission | "unsupported"; mode: ReminderMode; subscribed: boolean }): { note: string; allow: boolean } {
  if (p.delayMinutes === null) return { note: "No reminders for chats waiting for your reply. Reminders you set yourself still arrive.", allow: false };
  if (p.support === "ios")
    return {
      note: "On iPhone and iPad, Safari shows reminders only while SocialHub is open. The SocialHub app reminds you even when it’s closed.",
      allow: false,
    };
  if (p.support === "none") return { note: "This browser shows reminders only while SocialHub is open.", allow: false };
  if (p.permission === "denied")
    return { note: "Notifications are blocked for this site in your browser settings, so reminders show only while SocialHub is open.", allow: false };
  if (p.permission === "default")
    return {
      note: p.mode === "account" ? "Allow notifications to get reminders while SocialHub is closed." : "Allow notifications to get reminders in other tabs.",
      allow: true,
    };
  if (p.mode === "demo") return { note: "In this demo, reminders show while SocialHub is open.", allow: false };
  if (p.mode === "guest") return { note: "Reminders show while SocialHub is open. With an account they also arrive when it’s closed.", allow: false };
  return p.subscribed
    ? { note: "Reminders arrive even when SocialHub is closed. They name the chat, never the message.", allow: false }
    : { note: "Reminders show while SocialHub is open.", allow: false };
}

