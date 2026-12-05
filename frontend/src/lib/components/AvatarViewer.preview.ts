import { createElement, type ComponentProps } from "react";
import { ViewerAiLabel } from "./AvatarViewer";
import type AvatarViewer from "./AvatarViewer";

const picture = `data:image/svg+xml,${encodeURIComponent(
  '<svg xmlns="http://www.w3.org/2000/svg" width="480" height="600"><rect width="480" height="600" fill="#167b80"/><circle cx="240" cy="260" r="130" fill="#d27b32"/></svg>',
)}`;
export default {
  "aria-label": "Profile picture",
  onClose: () => document.dispatchEvent(new CustomEvent("preview-action", { detail: "close" })),
  header: (close) => createElement("div", { className: "av-heading" },
    createElement("h2", null, "Profile picture"), createElement("button", { className: "button outline", onClick: close }, "Close")),
  children: createElement("img", { src: picture, alt: "Contact picture", "data-avatar-image": true }),
} satisfies ComponentProps<typeof AvatarViewer>;

/** An AI-generated public picture: the post viewer's "AI generated" label, top right next to Close. */
export const variants = {
  ai: {
    header: (close: () => void) => createElement("div", { className: "av-heading" },
      createElement("h2", null, "Profile picture"), createElement(ViewerAiLabel),
      createElement("button", { className: "button outline", onClick: close }, "Close")),
  },
};
