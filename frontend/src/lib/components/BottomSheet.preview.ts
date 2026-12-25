import { createElement } from "react";
import { picturePlaceholder } from "#lib/media";
import { MainButton } from "./ActionRow";

const close = () => document.dispatchEvent(new CustomEvent("preview-action", { detail: "close" }));

export default {
  "aria-label": "Add contact",
  children: "Scan a QR code or add a contact manually.",
  onClose: close,
};
export const variants = {
  /** The refined design's sheet: open it with `design=refined`. */
  picture: {
    heading: "Post later", note: "Tonight at 20:00", tint: "#7d4468",
    picture: createElement("img", { src: picturePlaceholder("sheet/later"), alt: "", style: { height: 180 } }),
    children: "Your post is shared at this time, also when the app is closed.",
    footer: createElement(MainButton, { icon: "check", label: "Set time" }),
  },
  plain: {
    heading: "How do you know Lena?", tint: "#3b5a37",
    children: "Only you see this. It decides who can see what you share with close friends.",
    footer: createElement(MainButton, { icon: "check", label: "Done" }),
  },
  steps: { heading: "New event", onBack: close, backLabel: "Back", children: "Second step" },
};
