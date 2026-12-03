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
