/**
 * Disappearing messages for whole chats (owner, 6 Dec 2026; docs/specs/disappearing-messages.md),
 * like Signal and WhatsApp: a timer per chat, set in chat info or from the line at the top of the
 * chat. It applies to messages sent after the change, counted from when they were sent; when the
 * time is up a message vanishes on every device. Accounts: the shared core keeps the setting
 * end-to-end encrypted and the server copy expires with the message; the demo keeps it in the
 * chat fixture. Apple: `DisappearingTimer` in SocialHubKit (same options and wording).
 */
import type { Conversation, GroupEvent, Message } from "./types";
import { t } from "./i18n";
import type { PlainKey } from "./chat-actions";
import { formatTime } from "./i18n/format";

/** Labels are message keys, translated when shown. */
export const DISAPPEARING_OPTIONS: readonly { seconds: number; labelKey: PlainKey; shortKey: PlainKey }[] = [
  { seconds: 0, labelKey: "common.off", shortKey: "common.off" },
  { seconds: 30, labelKey: "chats.disappear30s", shortKey: "chats.disappear30sShort" },
  { seconds: 300, labelKey: "chats.disappear5m", shortKey: "chats.disappear5mShort" },
  { seconds: 3600, labelKey: "chats.disappear1h", shortKey: "chats.disappear1hShort" },
  { seconds: 28800, labelKey: "chats.disappear8h", shortKey: "chats.disappear8hShort" },
  { seconds: 86400, labelKey: "chats.disappear1d", shortKey: "chats.disappear1dShort" },
  { seconds: 604800, labelKey: "chats.disappear1w", shortKey: "chats.disappear1wShort" },
  { seconds: 2419200, labelKey: "chats.disappear4w", shortKey: "chats.disappear4wShort" },
];

export const isDisappearingOption = (seconds: number) => DISAPPEARING_OPTIONS.some((option) => option.seconds === seconds);

/** "Off", "30 seconds", "1 hour" … */
export function disappearingLabel(seconds = 0): string {
  const option = DISAPPEARING_OPTIONS.find((entry) => entry.seconds === seconds);
  return option ? t(option.labelKey) : t("chats.disappearSeconds", { count: seconds });
}

/** The line at the top of the chat history. */
export function disappearingTopLine(seconds = 0): string {
  return seconds ? t("chats.disappearTopOn", { duration: disappearingLabel(seconds) }) : t("chats.disappearTopOff");
}

export const disappearingNote = () => t("chats.disappearNote");
export const disappearingAdminsOnly = () => t("chats.disappearAdminsOnly");

/** The system line of a change: "Marco set disappearing messages to 1 hour" (`name` null: you). */
export function disappearingSystemText(name: string | null, seconds = 0): string {
  if (seconds) {
    const duration = disappearingLabel(seconds);
    return name === null ? t("chats.sysTimerSetYou", { duration }) : t("chats.sysTimerSet", { name, duration });
  }
  return name === null ? t("chats.sysTimerOffYou") : t("chats.sysTimerOff", { name });
}

/** Who may change it: both people in a one-to-one chat; admins in a group. */
export function canChangeDisappearing(chat: Conversation): boolean {
  if (chat.disappearingCanChange !== undefined) return chat.disappearingCanChange;
  return chat.group ? chat.group.admins.includes("me") : true;
}

/** Messages that vanish with the timer (not system lines, not uploads still sending). */
const timed = (message: Message) => !message.system;

/** "Disappears in 59 min" (the timer glyph's label). */
export function disappearsIn(expiresAt: string, now = Date.now()): string {
  const left = Math.max(0, new Date(expiresAt).getTime() - now) / 1000;
  if (left < 60) return t("chats.disappearsInSeconds", { count: Math.max(1, Math.ceil(left)) });
  if (left < 3600) return t("chats.disappearsInMinutes", { count: Math.ceil(left / 60) });
  if (left < 86400) return t("chats.disappearsInHours", { count: Math.ceil(left / 3600) });
  return t("chats.disappearsInDays", { count: Math.ceil(left / 86400) });
}

/**
 * The demo: change the setting, with the system line every member sees. Messages already sent
 * keep their timer; new ones get `expiresAt` when they are sent (`stampDemoMessage`).
 */
export function setDemoDisappearing(chat: Conversation, seconds: number, now = new Date()) {
  if (!isDisappearingOption(seconds) || (chat.disappearing ?? 0) === seconds) return;
  chat.disappearing = seconds;
  const event: GroupEvent = { type: "timer", seconds };
  chat.messages = [...chat.messages, {
    id: crypto.randomUUID(), authorId: "me", text: "", system: event, sequence: now.getTime(),
    sentAt: now.toISOString(), time: formatTime(now, { hour: "2-digit", minute: "2-digit" }),
  }];
}

/** The demo: a message sent while the timer is on vanishes that long after it was sent. */
export function stampDemoMessage(chat: Conversation, message: Message) {
  if (!chat.disappearing || message.expiresAt || !timed(message)) return;
  const sent = message.sentAt ? new Date(message.sentAt).getTime() : Date.now();
  message.expiresAt = new Date(sent + chat.disappearing * 1000).toISOString();
}

/**
 * The demo: stamp every message after the newest timer change (yours, theirs, media) that has no
 * expiry yet. True when something changed.
 */
export function stampDemoChat(chat: Conversation): boolean {
  if (!chat.disappearing) return false;
  let from = -1;
  chat.messages.forEach((message, index) => { if (message.system?.type === "timer") from = index; });
  let changed = false;
  for (const message of chat.messages.slice(from + 1)) {
    if (message.expiresAt || message.upload || !timed(message)) continue;
    stampDemoMessage(chat, message);
    changed = true;
  }
  return changed;
}

/** Remove messages whose time is up; true when something went. */
export function pruneExpired(chat: Conversation, now = Date.now()): boolean {
  const kept = chat.messages.filter((message) => !message.expiresAt || new Date(message.expiresAt).getTime() > now);
  if (kept.length === chat.messages.length) return false;
  chat.messages = kept;
  return true;
}

/** When the next message in these chats vanishes (ms epoch), if any. */
export function nextExpiry(chats: readonly Conversation[]): number | undefined {
  let next: number | undefined;
  for (const chat of chats) for (const message of chat.messages) {
    if (!message.expiresAt) continue;
    const at = new Date(message.expiresAt).getTime();
    if (next === undefined || at < next) next = at;
  }
  return next;
}
