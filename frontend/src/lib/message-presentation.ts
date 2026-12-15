import type { Message } from "./types";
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
