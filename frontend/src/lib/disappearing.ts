/**
 * Disappearing messages for whole chats (owner, 6 Dec 2026; docs/specs/disappearing-messages.md),
 * like Signal and WhatsApp: a timer per chat, set in chat info or from the line at the top of the
 * chat. It applies to messages sent after the change, counted from when they were sent; when the
 * time is up a message vanishes on every device. Accounts: the shared core keeps the setting
 * end-to-end encrypted and the server copy expires with the message; the demo keeps it in the
 * chat fixture. Apple: `DisappearingTimer` in SocialHubKit (same options and wording).
 */
import type { Conversation, GroupEvent, Message } from "./types";

export const DISAPPEARING_OPTIONS: readonly { seconds: number; label: string; short: string }[] = [
  { seconds: 0, label: "Off", short: "Off" },
  { seconds: 30, label: "30 seconds", short: "30 s" },
  { seconds: 300, label: "5 minutes", short: "5 min" },
  { seconds: 3600, label: "1 hour", short: "1 h" },
  { seconds: 28800, label: "8 hours", short: "8 h" },
  { seconds: 86400, label: "1 day", short: "1 day" },
  { seconds: 604800, label: "1 week", short: "1 week" },
  { seconds: 2419200, label: "4 weeks", short: "4 weeks" },
];

export const isDisappearingOption = (seconds: number) => DISAPPEARING_OPTIONS.some((option) => option.seconds === seconds);

/** "Off", "30 seconds", "1 hour" … */
export function disappearingLabel(seconds = 0): string {
  return DISAPPEARING_OPTIONS.find((option) => option.seconds === seconds)?.label ?? `${seconds} seconds`;
}

/** The line at the top of the chat history. */
export function disappearingTopLine(seconds = 0): string {
  return seconds ? `Messages disappear ${disappearingLabel(seconds)} after they’re sent.` : "Disappearing messages are off.";
}

export const DISAPPEARING_NOTE = "New messages in this chat disappear for everyone this long after they’re sent. Messages sent before a change keep their timer.";
export const DISAPPEARING_ADMINS_ONLY = "Only admins can change this.";

/** The system line of a change: "Marco set disappearing messages to 1 hour". */
export function disappearingSystemText(who: string, seconds = 0): string {
  return seconds ? `${who} set disappearing messages to ${disappearingLabel(seconds)}` : `${who} turned off disappearing messages`;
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
  if (left < 60) return `Disappears in ${Math.max(1, Math.ceil(left))} s`;
  if (left < 3600) return `Disappears in ${Math.ceil(left / 60)} min`;
  if (left < 86400) return `Disappears in ${Math.ceil(left / 3600)} h`;
  const days = Math.ceil(left / 86400);
  return `Disappears in ${days} ${days === 1 ? "day" : "days"}`;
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
    sentAt: now.toISOString(), time: now.toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" }),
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
