import { landscapePicture, portraitPicture } from "./profile-image-preview";

const fire = (detail: string) => () => document.dispatchEvent(new CustomEvent("preview-action", { detail }));
const callbacks = { onChoose: (file: File) => document.dispatchEvent(new CustomEvent("preview-action", { detail: `choose:${file.name}` })), onSave: fire("save"), onRemove: fire("remove") };
const rejected = (reason: string, kind = "private") => ({ kind, state: { step: "rejected", preview: portraitPicture, reason }, ...callbacks });

export default { kind: "private", state: { step: "empty" }, ...callbacks };
export const variants = {
  publicEmpty: { kind: "public", state: { step: "empty" }, ...callbacks },
  signup: { intro: true },
  preparing: { state: { step: "preparing" } },
  chosen: { state: { step: "chosen", preview: portraitPicture } },
  checking: { state: { step: "checking", preview: portraitPicture } },
  noFace: rejected("no_face"),
  aiGenerated: rejected("ai_generated"),
  explicit: rejected("explicit"),
  guidelines: rejected("guidelines", "public"),
  invalid: { kind: "private", state: { step: "rejected", reason: "invalid" }, ...callbacks },
  notAllowed: rejected("not_allowed", "public"),
  unavailable: rejected("unavailable"),
  suspended: rejected("suspended"),
  done: { state: { step: "done", preview: portraitPicture } },
  publicDone: { kind: "public", state: { step: "done", preview: landscapePicture }, ...callbacks },
  publicDoneAi: { kind: "public", state: { step: "done", preview: landscapePicture, ai: true }, ...callbacks },
};
