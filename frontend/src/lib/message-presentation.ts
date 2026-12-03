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

export function messageEditedTime(editedAt: number, sentAt?: string) {
  const edit = new Date(editedAt);
  const sent = sentAt ? new Date(sentAt) : new Date();
  return edit.toLocaleString([], {
    ...(edit.toDateString() !== sent.toDateString() ? { month: "short", day: "numeric" } as const : {}),
    hour: "2-digit",
    minute: "2-digit",
  });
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
