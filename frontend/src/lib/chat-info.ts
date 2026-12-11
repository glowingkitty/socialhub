/**
 * What the chat info page lists (owner, 5 Dec 2026; components/ChatInfo.tsx): everything shared
 * in a chat, newest first, from the messages on this device (accounts: decrypted by the core).
 * Deleted messages, view-once/timed media and call or group lines are left out. Apple: the same
 * rules in SocialHubKit `ChatInfoLogic` (tested with the same cases).
 */
import type { Conversation, Message } from "./types";
import type { PlainKey } from "./chat-actions";

export type ChatInfoTab = "media" | "files" | "voice" | "links";

/** Labels and empty states are message keys, translated when shown. */
export const CHAT_INFO_TABS: { id: ChatInfoTab; labelKey: PlainKey }[] = [
  { id: "media", labelKey: "chats.infoTabMedia" },
  { id: "files", labelKey: "chats.infoTabFiles" },
  { id: "voice", labelKey: "chats.infoTabVoice" },
  { id: "links", labelKey: "chats.infoTabLinks" },
];

export const CHAT_INFO_EMPTY: Record<ChatInfoTab, { titleKey: PlainKey; bodyKey: PlainKey }> = {
  media: { titleKey: "chats.infoEmptyMediaTitle", bodyKey: "chats.infoEmptyMediaBody" },
  files: { titleKey: "chats.infoEmptyFilesTitle", bodyKey: "chats.infoEmptyFilesBody" },
  voice: { titleKey: "chats.infoEmptyVoiceTitle", bodyKey: "chats.infoEmptyVoiceBody" },
  links: { titleKey: "chats.infoEmptyLinksTitle", bodyKey: "chats.infoEmptyLinksBody" },
};

type Entry = { message: Message; index: number };

const listed = (message: Message) => !message.deleted && !message.expiry && !message.call && !message.system;

/** Media (photos and videos), files (PDFs included) and voice messages, newest first. */
export function chatInfoItems(chat: Conversation) {
  const media: Entry[] = [], files: Entry[] = [], voice: Entry[] = [];
  for (const message of chat.messages) {
    if (!listed(message)) continue;
    message.media?.forEach((item, index) => {
      if (item.kind === "image" || item.kind === "video") media.push({ message, index });
      else if (item.kind === "audio") voice.push({ message, index });
      else if (item.kind === "file") files.push({ message, index });
    });
  }
  return { media: media.reverse(), files: files.reverse(), voice: voice.reverse() };
}

/** `http(s)` links in message texts (and link previews), newest first, each once per message. */
export function chatInfoLinks(chat: Conversation): { url: URL; message: Message }[] {
  const out: { url: URL; message: Message }[] = [];
  for (const message of [...chat.messages].reverse()) {
    if (!listed(message)) continue;
    const seen = new Set<string>();
    for (const raw of linksIn(message.text ?? "")) {
      let url: URL;
      try { url = new URL(raw); } catch { continue; }
      if (url.protocol !== "https:" && url.protocol !== "http:") continue;
      if (seen.has(url.href)) continue;
      seen.add(url.href);
      out.push({ url, message });
    }
  }
  return out;
}

/** The links in a text: `http(s)://…` and bare `www.…`, without trailing punctuation. */
export function linksIn(text: string): string[] {
  const found = text.match(/\b(?:https?:\/\/|www\.)[^\s<>"]+/gi) ?? [];
  return found.map((link) => {
    let value = link.replace(/[.,;:!?)\]}'’"»]+$/, "");
    // Keep a closing bracket that belongs to the link ("…/Foo_(bar)").
    if (/\(/.test(value) && link.slice(value.length).startsWith(")")) value += ")";
    return /^www\./i.test(value) ? `https://${value}` : value;
  });
}

