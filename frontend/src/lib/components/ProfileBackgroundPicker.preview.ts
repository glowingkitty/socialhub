import { landscapePicture } from "./profile-image-preview";

const fire = (detail: string) => () => document.dispatchEvent(new CustomEvent("preview-action", { detail }));
const callbacks = {
  onChoose: (file: File) => document.dispatchEvent(new CustomEvent("preview-action", { detail: `choose:${file.name}` })),
  onSave: (crop: unknown) => document.dispatchEvent(new CustomEvent("preview-action", { detail: `save:${JSON.stringify(crop)}` })),
  onReposition: fire("reposition"), onRemove: fire("remove"), onCancel: fire("cancel"),
};
const center = { x: 0.5, y: 0.5, zoom: 1 };
const crop = { header: center, card: center };
const moved = { header: { x: 0.2, y: 0.8, zoom: 2 }, card: { x: 0.9, y: 0.1, zoom: 1.5 } };

export default { kind: "private", state: { step: "empty" }, name: "Marco", ...callbacks };
export const variants = {
  publicEmpty: { kind: "public", state: { step: "empty" }, ...callbacks },
  preparing: { state: { step: "preparing" } },
  positioning: { state: { step: "positioning", preview: landscapePicture, crop, fresh: true } },
  repositioning: { kind: "public", state: { step: "positioning", preview: landscapePicture, crop: moved, fresh: false }, ...callbacks },
  checking: { state: { step: "checking", preview: landscapePicture, crop } },
  explicit: { state: { step: "rejected", preview: landscapePicture, crop, reason: "explicit" } },
  guidelines: { kind: "public", state: { step: "rejected", preview: landscapePicture, crop, reason: "guidelines" }, ...callbacks },
  unavailable: { state: { step: "rejected", preview: landscapePicture, crop, reason: "unavailable" } },
  done: { state: { step: "done", preview: landscapePicture, card: landscapePicture, crop: moved } },
  publicDoneAi: { kind: "public", state: { step: "done", preview: landscapePicture, card: landscapePicture, crop, ai: true }, ...callbacks },
  compactEmpty: { compact: true, state: { step: "empty" } },
  compactDone: { compact: true, kind: "public", state: { step: "done", preview: landscapePicture, card: landscapePicture, crop, ai: true }, ...callbacks },
};
