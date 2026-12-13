import { applyReaction } from "./chat-reactions";
import { DEMO_TODAY, postDate } from "./list-groups";
import type { Conversation, LinkPreview, Message, MessageAction, MessageMention, MessageSticker, SharedItem } from "./types";

export function recentFixtureChats(chats: Conversation[]) {
  function activity(chat: Conversation) {
    const last = chat.messages.at(-1);
    return Date.parse(last?.sentAt ?? "") || postDate(last?.time ?? "", DEMO_TODAY)?.getTime() || 0;
  }
  return [...chats].filter((chat) => !chat.archived).sort((a, b) => activity(b) - activity(a));
}

export function appendFixtureMessage(chat: Conversation, text: string, sticker?: MessageSticker, now = new Date(),
  replyTo?: string, linkPreview?: LinkPreview, mentions?: MessageMention[], shared?: SharedItem) {
  const message: Message = {
    id: crypto.randomUUID(),
    authorId: "me",
    sequence: now.getTime(),
    replyTo,
    text,
    ...(sticker ? { sticker } : {}),
    ...(linkPreview ? { linkPreview } : {}),
    ...(mentions?.length ? { mentions } : {}),
    ...(shared ? { shared } : {}),
    sentAt: now.toISOString(),
    time: now.toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" }),
  };
  chat.messages.push(message);
  return message;
}

export function applyFixtureMessageAction(chat: Conversation, action: MessageAction) {
  if (action.kind === "hide") {
    chat.messages = chat.messages.filter(({ id }) => !action.messages.includes(id));
    return;
  }
  if (action.kind === "clear") {
    chat.messages = chat.messages.filter(({ sequence }) => (sequence ?? 0) > action.through);
    return;
  }
  const message = chat.messages.find(({ id }) => id === action.message);
  if (!message) return;
  switch (action.kind) {
    case "edit":
      message.text = action.text;
      delete message.linkPreview;
      delete message.place;
      message.edited = true;
      message.editedAt = Date.now();
      break;
    case "delete":
      chat.messages = chat.messages.map((entry) => entry.id === message.id ? {
        id: message.id, authorId: message.authorId, sequence: message.sequence, time: message.time,
        text: "This message was deleted", deleted: true,
      } : entry);
      break;
    case "pin":
      message.pinnedAt = action.pinned ? Date.now() : undefined;
      break;
    case "react": {
      message.reactions = applyReaction(message.reactions, action.emoji, action.active);
      break;
    }
    case "open_media":
      if (message.expiry) {
        message.expiry.status = "opened";
        if (message.expiry.policy.kind === "timed") message.expiry.ends_at = Date.now() + message.expiry.policy.seconds * 1000;
      }
      break;
    case "close_media":
      if (message.expiry?.policy.kind === "once") {
        message.expiry.status = "expired";
        message.media = undefined;
        message.text = "";
      }
      break;
  }
}
