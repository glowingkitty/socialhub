import type { ComponentProps } from "react";
import type ChatMediaComposer from "./ChatMediaComposer";

function photo(color: string, name: string) {
  const canvas = Object.assign(document.createElement("canvas"), { width: 240, height: 320 });
  const ctx = canvas.getContext("2d")!;
  ctx.fillStyle = color;
  ctx.fillRect(0, 0, canvas.width, canvas.height);
  ctx.fillStyle = "#ffd8a9";
  ctx.fillRect(30, 50, 180, 90);
  const bytes = Uint8Array.from(atob(canvas.toDataURL("image/png").split(",")[1]), (value) => value.charCodeAt(0));
  return new File([bytes], name, { type: "image/png" });
}

export default {
  chatName: "Friday Makers",
  initialFiles: [photo("#237a7a", "Workshop.png"), photo("#825544", "Woodwork.png")],
  initialCaption: "",
  canExpire: true,
  limit: 10,
  onClose: () => {},
  onSend: async (caption, files, expiry) => {
    window.dispatchEvent(new CustomEvent("chat-media-preview-send", { detail: { caption, files, expiry } }));
  },
} satisfies ComponentProps<typeof ChatMediaComposer>;
