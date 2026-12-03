import { createElement, type ComponentProps } from "react";
import type ChatMessageActions from "./ChatMessageActions";
import MessageBubble from "./MessageBubble";

const message = { id: "original", authorId: "me", text: "The workshop opens at six.", time: "16:12", canEdit: true, canDelete: true };

export default {
  message,
  children: createElement(MessageBubble, { message, own: true }),
  onSelect: () => {},
  onReply: () => window.dispatchEvent(new CustomEvent("chat-preview-action", { detail: "reply" })),
  onCopy: () => {},
  onPin: () => {},
  onReact: (emoji) => window.dispatchEvent(new CustomEvent("chat-preview-reaction", { detail: emoji })),
  onDialog: (kind, emoji) => window.dispatchEvent(new CustomEvent("chat-preview-dialog", { detail: [kind, emoji ?? ""].join(":") })),
} satisfies ComponentProps<typeof ChatMessageActions>;

/** My ❤️ next to Lena's 👍: my chip removes my reaction in one tap, Lena's lists who reacted. */
export const variants = {
  reacted: {
    message: {
      ...message,
      reactions: [
        { emoji: "❤️", people: [{ id: "me", name: "You" }], mine: true },
        { emoji: "👍", people: [{ id: "lena", name: "Lena" }], mine: false },
      ],
    },
  },
  incoming: {
    message: { id: "incoming", authorId: "lena", text: "See you there!", time: "16:14" },
    children: createElement(MessageBubble, {
      message: { id: "incoming", authorId: "lena", text: "See you there!", time: "16:14" },
      own: false, authorName: "Lena",
    }),
  },
};
