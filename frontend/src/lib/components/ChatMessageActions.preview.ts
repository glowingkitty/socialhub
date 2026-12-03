import type { ComponentProps } from "react";
import type ChatMessageActions from "./ChatMessageActions";

export default {
  message: { id: "original", authorId: "me", text: "The workshop opens at six.", time: "16:12", canEdit: true, canDelete: true },
  children: "The workshop opens at six.",
  onSelect: () => {},
  onReply: () => {},
  onCopy: () => {},
  onPin: () => {},
  onReact: (emoji) => window.dispatchEvent(new CustomEvent("chat-preview-reaction", { detail: emoji })),
  onDialog: () => {},
} satisfies ComponentProps<typeof ChatMessageActions>;
