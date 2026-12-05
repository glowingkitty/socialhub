/**
 * What the chat info page lists (owner, 5 Dec 2026; components/ChatInfo.tsx): everything shared
 * in a chat, newest first, from the messages on this device (accounts: decrypted by the core).
 * Deleted messages, view-once/timed media and call or group lines are left out. Apple: the same
 * rules in SocialHubKit `ChatInfoLogic` (tested with the same cases).
 */
import type { Conversation, Message } from "./types";

export type ChatInfoTab = "media" | "files" | "voice" | "links";

export const CHAT_INFO_TABS: { id: ChatInfoTab; label: string }[] = [
  { id: "media", label: "Media" },
  { id: "files", label: "Files" },
  { id: "voice", label: "Voice messages" },
  { id: "links", label: "Links" },
];

export const CHAT_INFO_EMPTY: Record<ChatInfoTab, { title: string; body: string }> = {
  media: { title: "No photos or videos yet", body: "Photos and videos you send each other in this chat show up here." },
  files: { title: "No files yet", body: "Documents and other files from this chat show up here." },
  voice: { title: "No voice messages yet", body: "Voice messages from this chat show up here." },
  links: { title: "No links yet", body: "Links you send each other in this chat show up here." },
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

