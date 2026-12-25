import type { Message } from "./types";
import { formatDate, formatTime, locale } from "./i18n/format";
import { fnv1a } from "./media";

/** Linkify explicit web URLs and www addresses without rewriting the message text. */
export function messageTextParts(text: string): { text: string; href?: string }[] {
  const parts: { text: string; href?: string }[] = [];
  let end = 0;
  for (const match of text.matchAll(/(?<![\p{L}\p{N}_@/])(?:https?:\/\/|www\.)[^\s<>"`]+/giu)) {
    let label = match[0].replace(/[.,!?;:'’”]+$/u, "");
    while (label.endsWith(")") && label.split(")").length > label.split("(").length) label = label.slice(0, -1);
    label = label.replace(/[\]}]+$/u, "");
    let url: URL;
    try { url = new URL(/^www\./i.test(label) ? `https://${label}` : label); }
    catch { continue; }
    if (!url.hostname || url.username || url.password) continue;
    const start = match.index;
    if (start > end) parts.push({ text: text.slice(end, start) });
    parts.push({ text: label, href: url.href });
    end = start + label.length;
  }
  if (end < text.length) parts.push({ text: text.slice(end) });
  return parts;
}

const recentMessageTime = new Intl.DateTimeFormat(undefined, { timeStyle: "short" });
const olderMessageTime = new Intl.DateTimeFormat(undefined, { dateStyle: "medium", timeStyle: "short" });

export function messageTime(message: Pick<Message, "sentAt" | "time">, now = Date.now()) {
  const sent = message.sentAt ? Date.parse(message.sentAt) : NaN;
  if (!Number.isFinite(sent)) return message.time;
  return (now - sent > 86_400_000 ? olderMessageTime : recentMessageTime).format(sent);
}

const dayNumber = (date: Date) => Date.UTC(date.getFullYear(), date.getMonth(), date.getDate()) / 86_400_000;
const sentDate = (sentAt?: string) => {
  const date = sentAt ? new Date(sentAt) : undefined;
  return date && Number.isFinite(date.getTime()) ? date : undefined;
};

/** The day above a run of messages in the refined chat: "Today", "Yesterday", "Wednesday", "14 June 2025". */
export function messageDay(sentAt?: string, now = Date.now()): string | undefined {
  const sent = sentDate(sentAt);
  if (!sent) return undefined;
  const days = dayNumber(new Date(now)) - dayNumber(sent);
  if (days === 0 || days === 1) {
    const word = new Intl.RelativeTimeFormat(locale(), { numeric: "auto" }).format(-days, "day");
    return word.charAt(0).toLocaleUpperCase(locale()) + word.slice(1);
  }
  return days > 1 && days < 7 ? formatDate(sent, { weekday: "long" }) : formatDate(sent, { dateStyle: "long" });
}
/** The clock time alone: the refined chat names the day above. */
export function messageClock(message: Pick<Message, "sentAt" | "time">): string {
  const sent = sentDate(message.sentAt);
  return sent ? formatTime(sent) : /\d/.test(message.time) ? message.time : "";
}
/** A chat row's time in the refined list: the clock today, then the day, then a short date. */
export function chatRowTime(message: Pick<Message, "sentAt" | "time">, now = Date.now()): string {
  const sent = sentDate(message.sentAt);
  if (!sent) return message.time;
  const days = dayNumber(new Date(now)) - dayNumber(sent);
  if (days === 0) return formatTime(sent);
  return days > 0 && days < 7 ? messageDay(message.sentAt, now)! : formatDate(sent, { dateStyle: "short" });
}

/** Give each sender its own palette slot, including authors who have since left the group. */
export function senderColorSlots(ids: readonly string[]) {
  const slots = new Map<string, number>();
  const used = new Set<number>();
  for (const id of [...new Set(ids)].sort()) {
    let slot = used.size;
    if (slot < 8) {
      slot = fnv1a(id) % 8;
      while (used.has(slot)) slot = (slot + 1) % 8;
    }
    used.add(slot);
    slots.set(id, slot);
  }
  return slots;
}


/** Find the newest matching row without copying the conversation for a list preview. */
export function lastMatchingMessage<T>(messages: readonly T[], matches: (message: T) => boolean) {
  for (let index = messages.length - 1; index >= 0; index--) {
    const message = messages[index];
    if (matches(message)) return message;
  }
}
