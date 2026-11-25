import { DEMO_TODAY, postDate } from "./list-groups";
import type { Conversation, MessageSticker } from "./types";

export function recentFixtureChats(chats: Conversation[]) {
  function activity(chat: Conversation) {
    const last = chat.messages.at(-1);
    return Date.parse(last?.sentAt ?? "") || postDate(last?.time ?? "", DEMO_TODAY)?.getTime() || 0;
  }
  return [...chats].filter((chat) => !chat.archived).sort((a, b) => activity(b) - activity(a));
}

export function appendFixtureMessage(chat: Conversation, text: string, sticker?: MessageSticker) {
  const now = new Date();
  chat.messages.push({
    id: crypto.randomUUID(),
    authorId: "me",
    text,
    ...(sticker ? { sticker } : {}),
    sentAt: now.toISOString(),
    time: now.toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" }),
  });
}
