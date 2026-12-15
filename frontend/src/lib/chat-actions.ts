import { lastMatchingMessage } from "#lib/message-presentation";
/**
 * Chat list actions (swipe, ⋯ menu, right-click), as pure helpers over browser-local
 * conversations. Swipe right reveals Unread → Pin → Remind; swipe left Archive → Delete →
 * Mute. A full swipe past the lock-in point triggers the first action of that side
 * (Unread on the right, Archive on the left).
 */
import type { Conversation } from "./types";
import { t, type MessageKey, type MessageParams } from "./i18n";
import { formatDate, formatTime } from "./i18n/format";
import { DEMO_TODAY, postDate } from "./list-groups";

export type SwipeSide = "start" | "end";
export type ChatAction = "unread" | "pin" | "remind" | "archive" | "delete" | "mute";
/** In reveal order: the first is uncovered first and is the full-swipe action. */
export const SIDE_ACTIONS: Record<SwipeSide, ChatAction[]> = {
  start: ["unread", "pin", "remind"],
  end: ["archive", "delete", "mute"],
};
/** Width of one action button (px). */
export const ACTION_WIDTH = 76;
/** Fully open: all three buttons of a side. */
export const OPEN_WIDTH = ACTION_WIDTH * 3;

/** The point (px) past which a full swipe locks in: beyond the open buttons, or 60% of the row. */
export function lockInPoint(rowWidth: number) {
  return Math.max(OPEN_WIDTH + 48, rowWidth * 0.6);
}

/** Finger travel → row offset: 1:1 up to the limit, then rubber-band resistance. */
export function rubberBand(travel: number, limit: number) {
  const distance = Math.abs(travel);
  if (distance <= limit) return travel;
  const over = distance - limit;
  return Math.sign(travel) * (limit + over * 0.35);
}

/** How many buttons of a side a given offset uncovers (0–3), in reveal order. */
export function revealedCount(offset: number) {
  return Math.max(0, Math.min(3, Math.ceil(Math.abs(offset) / ACTION_WIDTH - 0.15)));
}

/** Where a released row goes: closed, open (buttons tappable), or the full-swipe action. */
export function releaseTarget(offset: number, rowWidth: number): "closed" | "open" | "full" {
  const distance = Math.abs(offset);
  if (distance >= lockInPoint(rowWidth)) return "full";
  if (distance >= ACTION_WIDTH * 0.5) return "open";
  return "closed";
}

export const sideOf = (offset: number): SwipeSide => (offset > 0 ? "start" : "end");

/**
 * When a chat last had activity (ms since 1970; docs/specs/chat-list.md "Order"): the newest of
 * its last message, sent or received (the server's `created_at`, never the device clock's label),
 * and the server's `lastActivityAt` (a message this device hasn't loaded yet). Demo fixtures have
 * only a label ("Yesterday", "10:28"), read against the demo's today. `undefined`: no activity
 * known yet (a chat just started on this device).
 */
export function chatActivity(chat: Conversation): number | undefined {
  const last = lastMatchingMessage(chat.messages, message => !message.upload || !!message.sentAt);
  const sent = Date.parse(last?.sentAt ?? "");
  const server = Date.parse(chat.lastActivityAt ?? "");
  const times = [sent, server].filter(Number.isFinite);
  if (times.length) return Math.max(...times);
  const label = last?.time ? postDate(last.time, DEMO_TODAY)?.getTime() : undefined;
  return label ?? (last ? 0 : undefined);
}

/**
 * The chat list's order (web and Apple alike, `ChatActions.listOrder`): pinned chats first, then
 * newest activity first; a chat without activity yet (just started here) stays at the top of its
 * group; equal times keep the original order. Archived chats only in the archive.
 */
export function chatListOrder<T extends Conversation>(chats: T[], archived = false): T[] {
  const keyed = chats
    .filter((chat) => !!chat.archived === archived)
    .map((chat, index) => ({ chat, index, at: chatActivity(chat) ?? Infinity }));
  keyed.sort((a, b) => Number(!!b.chat.pinned) - Number(!!a.chat.pinned) || b.at - a.at || a.index - b.index);
  return keyed.map(({ chat }) => chat);
}

const WEEK = 7 * 24 * 60 * 60 * 1000;
/**
 * "Chats from the last month": the last activity is more than a week ago. Demo fixtures mark
 * their older chats with the day label "Monday" instead.
 */
export function isEarlierChat(chat: Conversation, now: Date): boolean {
  if (chat.pinned) return false;
  const last = chat.messages.at(-1);
  if (!last?.sentAt && !chat.lastActivityAt) return last?.time === "Monday";
  const at = chatActivity(chat);
  return at !== undefined && now.getTime() - at > WEEK;
}

export function isUnread(chat: Conversation) {
  return chat.unread > 0;
}
/** Mark as unread (one unread message) or as read. */
export function toggleUnread(chat: Conversation) {
  chat.unread = chat.unread > 0 ? 0 : 1;
}

/** A message key without placeholders: `t(key)` for labels kept as keys in data. */
export type PlainKey = { [K in MessageKey]: MessageParams[K] extends undefined ? K : never }[MessageKey];

export type MuteChoice = "1h" | "8h" | "1w" | "always";
/** Labels are message keys (translated at render time). */
export const MUTE_CHOICES: { id: MuteChoice; labelKey: PlainKey; doneKey: PlainKey }[] = [
  { id: "1h", labelKey: "chats.mute1h", doneKey: "chats.mutedFor1h" },
  { id: "8h", labelKey: "chats.mute8h", doneKey: "chats.mutedFor8h" },
  { id: "1w", labelKey: "chats.mute1w", doneKey: "chats.mutedFor1w" },
  { id: "always", labelKey: "chats.muteAlways", doneKey: "chats.muted" },
];
export function muteUntil(choice: MuteChoice, now: Date): string {
  if (choice === "always") return "always";
  const hours = choice === "1h" ? 1 : choice === "8h" ? 8 : 24 * 7;
  return new Date(now.getTime() + hours * 3600_000).toISOString();
}
export function isMuted(chat: Conversation, now: Date) {
  if (!chat.mutedUntil) return false;
  return chat.mutedUntil === "always" || Date.parse(chat.mutedUntil) > now.getTime();
}

export type RemindChoice = "1h" | "evening" | "morning" | "week";
export const REMIND_CHOICES: { id: RemindChoice; labelKey: PlainKey }[] = [
  { id: "1h", labelKey: "chats.remindIn1h" },
  { id: "evening", labelKey: "chats.remindEvening" },
  { id: "morning", labelKey: "chats.remindMorning" },
  { id: "week", labelKey: "chats.remindNextWeek" },
];
/** In 1 hour; this evening 18:00 (tomorrow's if past); tomorrow 09:00; next Monday 09:00. */
export function remindAt(choice: RemindChoice, now: Date): Date {
  if (choice === "1h") return new Date(now.getTime() + 3600_000);
  const at = new Date(now);
  if (choice === "evening") {
    at.setHours(18, 0, 0, 0);
    if (at <= now) at.setDate(at.getDate() + 1);
    return at;
  }
  if (choice === "morning") {
    at.setDate(at.getDate() + 1);
    at.setHours(9, 0, 0, 0);
    return at;
  }
  const untilMonday = ((8 - at.getDay()) % 7) || 7;
  at.setDate(at.getDate() + untilMonday);
  at.setHours(9, 0, 0, 0);
  return at;
}
/** Chats whose reminder is due at `now`. */
export function dueReminders<T extends Conversation>(chats: T[], now: Date): T[] {
  return chats.filter((chat) => chat.reminder && Date.parse(chat.reminder) <= now.getTime());
}
/** "Today 18:00", "Tomorrow 09:00", or a short date. */
export function reminderLabel(iso: string, now: Date) {
  const at = new Date(iso);
  const day = (date: Date) => new Date(date.getFullYear(), date.getMonth(), date.getDate()).getTime();
  const days = Math.round((day(at) - day(now)) / 86400_000);
  const time = formatTime(at, { hour: "2-digit", minute: "2-digit", hourCycle: "h23" });
  if (days === 0) return t("chats.reminderToday", { time });
  if (days === 1) return t("chats.reminderTomorrow", { time });
  return t("chats.reminderOnDate", { date: formatDate(at, { weekday: "short", day: "numeric", month: "short" }), time });
}

export const ACTION_LABEL = (action: ChatAction, chat: Conversation, now: Date) =>
  ({
    unread: isUnread(chat) ? t("chats.actionRead") : t("chats.actionUnread"),
    pin: chat.pinned ? t("chats.actionUnpin") : t("chats.actionPin"),
    remind: t("chats.actionRemind"),
    archive: chat.archived ? t("chats.actionUnarchive") : t("chats.actionArchive"),
    delete: t("common.delete"),
    mute: isMuted(chat, now) ? t("chats.actionUnmute") : t("chats.actionMute"),
  })[action];
