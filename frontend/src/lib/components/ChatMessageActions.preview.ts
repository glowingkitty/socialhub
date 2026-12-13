import { createElement, Fragment, type ComponentProps } from "react";
import type { Message } from "#lib/types";
import type ChatMessageActions from "./ChatMessageActions";
import MessageBubble from "./MessageBubble";
import MessageStatus from "./MessageStatus";

const message = { id: "original", authorId: "me", text: "The workshop opens at six.", time: "16:12", canEdit: true, canDelete: true };

export default {
  message,
  children: createElement(MessageBubble, { message, own: true }),
  onSelectText: () => {},
  onExitTextSelection: () => {},
  onSelect: () => {},
  onReply: () => window.dispatchEvent(new CustomEvent("chat-preview-action", { detail: "reply" })),
  onCopy: () => {},
  onPin: () => {},
  onReact: (emoji) => window.dispatchEvent(new CustomEvent("chat-preview-reaction", { detail: emoji })),
  onDialog: (kind, emoji) => window.dispatchEvent(new CustomEvent("chat-preview-dialog", { detail: [kind, emoji ?? ""].join(":") })),
} satisfies ComponentProps<typeof ChatMessageActions>;

/** My ❤️ next to Lena's 👍: my chip removes my reaction in one tap, Lena's lists who reacted. */
const pending = (phase: "failed" | "sending") => {
  const draft: Message = { ...message, upload: { phase, done: 0, total: 0 } };
  return { message: draft, children: createElement(Fragment, null,
    createElement(MessageBubble, { message: draft, own: true }),
    createElement(MessageStatus, { state: phase, onRetry: () => {} }),
  ) };
};
export const variants = {
  failed: pending("failed"),
  sending: pending("sending"),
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
