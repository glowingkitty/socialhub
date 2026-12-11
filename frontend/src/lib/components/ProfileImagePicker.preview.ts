import { landscapePicture, portraitPicture, widePicture } from "./profile-image-preview";

const fire = (detail: string) => () => document.dispatchEvent(new CustomEvent("preview-action", { detail }));
const callbacks = {
  onChoose: (file: File) => document.dispatchEvent(new CustomEvent("preview-action", { detail: `choose:${file.name}` })),
  onSave: (point?: unknown) => document.dispatchEvent(new CustomEvent("preview-action", { detail: point ? `save:${JSON.stringify(point)}` : "save" })),
  onRemove: fire("remove"), onReposition: fire("reposition"), onCancel: fire("cancel"),
};
const rejected = (reason: string, kind = "private") => ({ kind, state: { step: "rejected", preview: portraitPicture, reason }, ...callbacks });

export default { kind: "private", state: { step: "empty" }, ...callbacks };
export const variants = {
  publicEmpty: { kind: "public", state: { step: "empty" }, ...callbacks },
  signup: { intro: true },
  preparing: { state: { step: "preparing" } },
  cropping: { state: { step: "cropping", preview: widePicture, point: { x: 0.5, y: 0.5, zoom: 1 }, fresh: true } },
  faceCrop: { state: { step: "cropping", preview: portraitPicture, point: { x: 0.5, y: 0.25, zoom: 1.4 }, fresh: true } },
  publicCropping: { kind: "public", state: { step: "cropping", preview: widePicture, point: { x: 0.5, y: 0.5, zoom: 1 }, fresh: true } },
  repositioning: { state: { step: "cropping", preview: portraitPicture, point: { x: 0.5, y: 0.5, zoom: 1 }, fresh: false } },
  checking: { state: { step: "checking", preview: portraitPicture } },
  noFace: rejected("no_face"),
  aiGenerated: rejected("ai_generated"),
  explicit: rejected("explicit"),
  guidelines: rejected("guidelines", "public"),
  invalid: { kind: "private", state: { step: "rejected", reason: "invalid" }, ...callbacks },
  notAllowed: rejected("not_allowed", "public"),
  unavailable: rejected("unavailable"),
  paused: rejected("paused"),
  suspended: rejected("suspended"),
  done: { state: { step: "done", preview: portraitPicture } },
  publicDone: { kind: "public", state: { step: "done", preview: landscapePicture }, ...callbacks },
  /** Never shown with the AI label: the private picture can't be AI generated. */
  privateDoneAi: { state: { step: "done", preview: portraitPicture, ai: true } },
  publicDoneAi: { kind: "public", state: { step: "done", preview: landscapePicture, ai: true }, ...callbacks },
};
