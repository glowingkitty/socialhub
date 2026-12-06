import type { ChatMedia, Conversation, Message } from "#lib/types";

// Generated media only: a flat-colour SVG photo per tile (no external images).
const svg = (color: string) => `data:image/svg+xml,${encodeURIComponent(`<svg xmlns="http://www.w3.org/2000/svg" width="300" height="300"><rect width="300" height="300" fill="${color}"/><circle cx="210" cy="90" r="40" fill="#fed796"/></svg>`)}`;
const photo = (color: string): ChatMedia => ({ kind: "image", width: 300, height: 300, local: { thumb: svg(color), feed: svg(color), full: svg(color) } });
const video = (color: string): ChatMedia => ({ ...photo(color), kind: "video", duration: 14 });
const file = (filename: string, size: number, mime = "application/pdf"): ChatMedia => ({ kind: "file", width: 1, height: 1, filename, size, mime, local: { full: "data:application/octet-stream," } });
const message = (id: string, authorId: string, extra: Partial<Message>): Message => ({ id, authorId, text: "", time: "Tue 14:05", ...extra });

const full: Conversation = {
  id: "preview-info", personIds: ["lena"], title: "Lena", unread: 0,
  messages: [
    message("m1", "lena", { media: [photo("#346a63"), photo("#9b3d2e")] }),
    message("m2", "me", { media: [video("#4b2e60")] }),
    message("m3", "lena", { text: "The plan is on https://example.org/repair-cafe and the map at www.example.com/map." }),
    message("m4", "me", { media: [file("Workshop plan.pdf", 182_000), file("Budget.xlsx", 24_000, "application/vnd.ms-excel")] }),
    message("m5", "lena", { media: [photo("#c47a2c")] }),
  ],
};
const empty: Conversation = { id: "preview-info-empty", personIds: ["lena"], title: "Lena", unread: 0, messages: [] };
const noop = () => {};
const base = { canBlock: true, blocked: false, onBack: noop, onOpenProfile: noop, onOpenMedia: noop, onClear: noop, onBlock: async () => {}, onUnblock: async () => {}, onDisappearing: noop };

export default { ...base, chat: full };
export const variants = {
  files: { ...base, chat: full, initialTab: "files" },
  links: { ...base, chat: full, initialTab: "links" },
  empty: { ...base, chat: empty },
  emptyVoice: { ...base, chat: empty, initialTab: "voice" },
  blocked: { ...base, chat: full, blocked: true },
  /** Disappearing messages on (docs/specs/disappearing-messages.md). */
  disappearing: { ...base, chat: { ...full, disappearing: 3600 } },
  /** Account chats: the encryption line, from the core's `post_quantum` (both states). */
  postQuantum: { ...base, chat: { ...full, postQuantum: true }, live: true },
  classical: { ...base, chat: full, live: true },
};
